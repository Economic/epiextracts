# The extracts pipeline: setup here (packages, settings, registry, workers);
# the targets themselves are in targets/, one file per part:
#   inputs.R     release, price index and wage limits, lookups, recode context
#   basic.R      Basic and ORG: raw files, recoding, wage stage, unstamped files
#   may.R        May supplement, 1973-1981
#   march.R      March (ASEC)
#   summaries.R  per-year summaries of every extract
#   checks.R     validation gates on the summaries
#   release.R    variable notes, files stamped with the release version
#   docs.R       docs metadata and figure data for the Quarto site
# The comparison with Stata's published files is a script: scripts/check_parity.R.
# tar_manifest() lists every target; tar_visnetwork() shows how they connect.
source("./packages.R")
purrr::walk(list.files("./R", pattern = "\\.R$", full.names = TRUE, recursive = TRUE), source)

# the packages that shape the output must match renv.lock, or nothing runs
check_package_versions(
  "renv.lock",
  c("realtalk", "arrow", "dplyr", "haven", "readr", "targets", "assertr")
)

## CONFIGURATION
# Stable settings (paths, first year, skipped months): ../config/pipeline.yml.
# The latest month (../config/release.yml) reaches the data targets only
# through `years` and `year_spec`, so a new release rebuilds just the current
# year (see R/core/config.R); it also reaches the regression and new-month
# checks, which are cheap. The version reaches them through release_version.
pipeline_config_file <- "../config/pipeline.yml"
config <- read_pipeline_config(pipeline_config_file)
# each sample's targets see only their own settings (see sample_config())
basic_config <- sample_config(config, "basic")
may_config <- sample_config(config, "may")
march_config <- sample_config(config, "march")
# release version and latest year and month
release_month <- read_release_month("../config/release.yml")
latest_march <- read_latest_march("../config/release.yml")
# set parallelization parameters
worker_settings <- read_worker_settings(pipeline_config_file)
output_dir <- read_output_dir(pipeline_config_file)
# unstamped release files (R/write/stamp.R), written only when a year's data change
content_dir <- file.path(config$paths$cache, "files")
docs_dir <- read_output_dir(pipeline_config_file, "docs_dir")
# variable registry: what to compute and export (see R/core/registry.R)
registry <- read_registry("variables.csv")
# each kind of step gets only the registry columns it reads, so editing a
# label doesn't rerun the recodes (registry_slice())
recode_registry <- registry_slice(registry, "recode")
files_registry <- registry_slice(registry, "files")
# each sample's recode functions, as a function the commands call: targets
# tracks every recode function and the helpers they call, and an edit reruns
# only the samples that use it (recode_function_set())
basic_recode_functions <- recode_function_set(registry, c("census_basic", "unicon_basic"))
may_recode_functions <- recode_function_set(registry, "unicon_may")
march_recode_functions <- recode_function_set(registry, c("unicon_march", "census_march"))
value_labels <- readr::read_csv("value_labels.csv", col_types = "cdc", trim_ws = FALSE)

# cap each worker's memory as it starts, so a runaway worker errors out
# instead of exhausting the shared server
worker_arguments <- c(
  "--no-save",
  "--no-restore",
  "-e",
  worker_memory_limit(worker_settings$worker_memory_gb)
)

tar_option_set(
  format = "parquet",
  controller = crew::crew_controller_group(
    crew::crew_controller_local(
      name = "main",
      workers = worker_settings$workers,
      # a fresh worker process per target: memory left over from earlier
      # targets would otherwise build up against the cap
      tasks_max = worker_settings$worker_tasks_max,
      r_arguments = worker_arguments
    ),
    # one worker for the small docs branches, reused across many of them
    # (docs_resources below). Those targets run gc() first: R doesn't free a
    # dropped extract's memory-mapped storage on its own, so without it the
    # worker's virtual memory reached 14.7 GB of its 16 GB cap by the second
    # Basic year (failed on 2017, 2026-11-23); with it, 10.4 GB throughout
    crew::crew_controller_local(
      name = "docs",
      workers = 1,
      tasks_max = worker_settings$docs_worker_tasks_max,
      r_arguments = worker_arguments
    )
  ),
  resources = tar_resources(crew = tar_resources_crew(controller = "main"))
)
docs_resources <- tar_resources(crew = tar_resources_crew(controller = "docs"))

# the targets, in pipeline order (each file defines <part>_targets)
target_files <- c("inputs", "basic", "may", "march", "summaries", "checks", "release", "docs")
purrr::walk(target_files, ~ source(file.path("targets", paste0(.x, ".R"))))

list(
  inputs_targets,
  basic_targets,
  may_targets,
  march_targets,
  summaries_targets,
  checks_targets,
  release_targets,
  docs_targets
)
