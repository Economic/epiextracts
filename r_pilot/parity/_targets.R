# Parity check: the R extracts against Stata's published files, until cutover.
#
# Its own targets project (see _targets.yaml), run on demand from r_pilot/
# after the main pipeline has built the files:
#   Sys.setenv(TAR_PROJECT = "parity"); targets::tar_make()
# or `make parity` from the repo root. It reads the main pipeline's unstamped
# .feather files (cache/files/) and the published .dta files, caches the
# published values as parquet (cache/reference/), and writes
# reports/parity_values.csv and reports/parity_metadata.csv. parity_summary
# fails if anything differs outside parity_exceptions.csv /
# parity_metadata_exceptions.csv. Each year is a branch tracked by its files,
# so a rerun compares only the years whose R or published files changed.
source("./packages.R")
purrr::walk(list.files("./R", pattern = "\\.R$", full.names = TRUE, recursive = TRUE), source)

## CONFIGURATION
# the same settings as the main pipeline (_targets.R)
pipeline_config_file <- "../config/pipeline.yml"
config <- read_pipeline_config(pipeline_config_file)
basic_config <- sample_config(config, "basic")
may_config <- sample_config(config, "may")
march_config <- sample_config(config, "march")
release_month <- read_release_month("../config/release.yml")
latest_march <- read_latest_march("../config/release.yml")
worker_settings <- read_worker_settings(pipeline_config_file)
# the main pipeline's unstamped release files (R/write/stamp.R)
content_dir <- file.path(config$paths$cache, "files")

# registry columns the comparisons read (registry_slice())
registry <- read_registry("variables.csv")
parity_registry <- registry_slice(registry, "parity")
files_registry <- registry_slice(registry, "files")
value_labels <- readr::read_csv("value_labels.csv", col_types = "cdc", trim_ws = FALSE)

# the same memory cap per worker as the main pipeline: a Basic year's
# comparison holds the keys plus a batch of columns from each side (~1.6 GB)
worker_arguments <- c(
  "--no-save",
  "--no-restore",
  "-e",
  worker_memory_limit(worker_settings$worker_memory_gb)
)

tar_option_set(
  format = "parquet",
  controller = crew::crew_controller_local(
    name = "main",
    workers = worker_settings$workers,
    tasks_max = worker_settings$worker_tasks_max,
    r_arguments = worker_arguments
  )
)

tar_assign({
  ###############
  # INPUT FILES #
  ###############
  release_file <- "../config/release.yml" |>
    tar_file()

  # the release version, for the data label in the metadata comparison
  release_version <- read_release_version(release_file) |>
    tar_target(format = "rds")

  # Stata's price index (CPI-U-RS), to rebuild Stata's wage limits
  cpi_file <- file.path(basic_config$paths$suppdata, "cpiurs_extended.csv") |>
    tar_file()

  cpi_projection_file <- "../config/cpi_projection.yml" |>
    tar_file()

  # known value differences (sample, variable, months, reason)
  parity_exceptions_file <- "parity_exceptions.csv" |>
    tar_file()

  # intended metadata differences (corrected labels)
  parity_metadata_exceptions_file <- "parity_metadata_exceptions.csv" |>
    tar_file()

  # each sample's years, as the main pipeline sets them
  years <- pipeline_years(basic_config, release_month) |>
    tar_target(format = "rds")

  year_spec <- build_year_spec(years, basic_config, release_month) |>
    tar_target(pattern = map(years), iteration = "list", format = "rds")

  may_years <- may_config$may_years |>
    tar_target(format = "rds")

  march_years <- seq(march_config$march_first_year, latest_march) |>
    tar_target(format = "rds")

  ###############
  # WAGE LIMITS #
  ###############
  # the R pipeline's limits (chained CPI-U) and Stata's (CPI-U-RS); wages
  # outside the range both share are set aside, since only one pipeline trims
  # them. The index is package data, so cpi always reruns (instantly)
  cpi <- cpi_annual_fun(cpi_projection_file) |>
    tar_target(cue = tar_cue(mode = "always"))

  wage_bounds <- build_wage_bounds(cpi, c(years, may_years)) |>
    tar_target()

  reference_wage_bounds <- build_wage_bounds(cpi_u_rs_annual_fun(cpi_file, cpi_projection_file)) |>
    tar_target()

  parity_wage_bounds <- shared_wage_bounds(wage_bounds, reference_wage_bounds) |>
    tar_target()

  ##############
  # EXCEPTIONS #
  ##############
  parity_exceptions <- read_parity_exceptions(parity_exceptions_file) |>
    tar_target()

  # each sample's exceptions: an edit for one sample reruns only its comparisons
  parity_exceptions_basic <- dplyr::filter(parity_exceptions, sample == "basic") |>
    tar_target()

  parity_exceptions_org <- dplyr::filter(parity_exceptions, sample == "org") |>
    tar_target()

  parity_exceptions_may <- dplyr::filter(parity_exceptions, sample == "may") |>
    tar_target()

  parity_exceptions_march <- dplyr::filter(parity_exceptions, sample == "march") |>
    tar_target()

  ###############
  # BASIC / ORG #
  ###############
  # the R files (main pipeline) and the published files, per year
  basic_feather <- content_file_paths(year_spec, "basic", content_dir) |>
    tar_target(pattern = map(year_spec), format = "file")

  org_feather <- content_file_paths(year_spec, "org", content_dir) |>
    tar_target(pattern = map(year_spec), format = "file")

  reference_basic_dta <- reference_dta_path(year_spec, "basic", basic_config) |>
    tar_target(pattern = map(year_spec), format = "file")

  reference_org_dta <- reference_dta_path(year_spec, "org", basic_config) |>
    tar_target(pattern = map(year_spec), format = "file")

  # published values cached as parquet, read once per published file
  reference_basic_parquet <- cache_reference_year(reference_basic_dta, basic_config$paths$cache) |>
    tar_target(pattern = map(reference_basic_dta), format = "file")

  reference_org_parquet <- cache_reference_year(reference_org_dta, basic_config$paths$cache) |>
    tar_target(pattern = map(reference_org_dta), format = "file")

  reference_basic_meta <- reference_metadata(reference_basic_dta) |>
    tar_target(pattern = map(reference_basic_dta), iteration = "list", format = "rds")

  reference_org_meta <- reference_metadata(reference_org_dta) |>
    tar_target(pattern = map(reference_org_dta), iteration = "list", format = "rds")

  # values, column by column in batches (low memory)
  parity_basic_values <- compare_values_year(
    basic_feather,
    reference_basic_parquet,
    parity_registry,
    "basic",
    parity_exceptions_basic,
    wage_bounds = parity_wage_bounds
  ) |>
    tar_target(pattern = map(basic_feather, reference_basic_parquet))

  parity_org_values <- compare_values_year(
    org_feather,
    reference_org_parquet,
    parity_registry,
    "org",
    parity_exceptions_org,
    wage_bounds = parity_wage_bounds
  ) |>
    tar_target(pattern = map(org_feather, reference_org_parquet))

  # labels, column order and data label: the registry spec against the published header
  parity_basic_metadata <- compare_metadata_year(
    reference_basic_meta,
    files_registry,
    value_labels,
    "basic",
    years,
    data_label("basic", release_version)
  ) |>
    tar_target(pattern = map(reference_basic_meta, years))

  parity_org_metadata <- compare_metadata_year(
    reference_org_meta,
    files_registry,
    value_labels,
    "org",
    years,
    data_label("org", release_version)
  ) |>
    tar_target(pattern = map(reference_org_meta, years))

  #######
  # MAY #
  #######
  may_feather <- content_file_paths(annual_spec(may_years), "may", content_dir) |>
    tar_target(pattern = map(may_years), format = "file")

  reference_may_dta <- reference_dta_path(annual_spec(may_years), "may", may_config) |>
    tar_target(pattern = map(may_years), format = "file")

  reference_may_parquet <- cache_reference_year(reference_may_dta, may_config$paths$cache) |>
    tar_target(pattern = map(reference_may_dta), format = "file")

  reference_may_meta <- reference_metadata(reference_may_dta) |>
    tar_target(pattern = map(reference_may_dta), iteration = "list", format = "rds")

  parity_may_values <- compare_values_year(
    may_feather,
    reference_may_parquet,
    parity_registry,
    "may",
    parity_exceptions_may,
    wage_bounds = parity_wage_bounds
  ) |>
    tar_target(pattern = map(may_feather, reference_may_parquet))

  parity_may_metadata <- compare_metadata_year(
    reference_may_meta,
    files_registry,
    value_labels,
    "may",
    may_years,
    data_label("may", release_version)
  ) |>
    tar_target(pattern = map(reference_may_meta, may_years))

  #########
  # MARCH #
  #########
  # no wage stage, so no wage limits
  march_feather <- content_file_paths(annual_spec(march_years, 3), "march", content_dir) |>
    tar_target(pattern = map(march_years), format = "file")

  reference_march_dta <- reference_dta_path(annual_spec(march_years, 3), "march", march_config) |>
    tar_target(pattern = map(march_years), format = "file")

  reference_march_parquet <- cache_reference_year(reference_march_dta, march_config$paths$cache) |>
    tar_target(pattern = map(reference_march_dta), format = "file")

  reference_march_meta <- reference_metadata(reference_march_dta) |>
    tar_target(pattern = map(reference_march_dta), iteration = "list", format = "rds")

  parity_march_values <- compare_values_year(
    march_feather,
    reference_march_parquet,
    parity_registry,
    "march",
    parity_exceptions_march
  ) |>
    tar_target(pattern = map(march_feather, reference_march_parquet))

  parity_march_metadata <- compare_metadata_year(
    reference_march_meta,
    files_registry,
    value_labels,
    "march",
    march_years,
    data_label("march", release_version)
  ) |>
    tar_target(pattern = map(reference_march_meta, march_years))

  ###########
  # REPORTS #
  ###########
  parity_values_csv <- create_csv(
    dplyr::bind_rows(
      parity_basic_values,
      parity_org_values,
      parity_may_values,
      parity_march_values
    ),
    file.path(basic_config$paths$reports, "parity_values.csv")
  ) |>
    tar_file()

  parity_metadata_csv <- create_csv(
    dplyr::bind_rows(
      parity_basic_metadata,
      parity_org_metadata,
      parity_may_metadata,
      parity_march_metadata
    ),
    file.path(basic_config$paths$reports, "parity_metadata.csv")
  ) |>
    tar_file()

  # fails on any mismatch outside the exceptions; both reports are written either way
  parity_summary <- parity_gate(
    dplyr::bind_rows(
      parity_basic_values,
      parity_org_values,
      parity_may_values,
      parity_march_values
    ),
    dplyr::bind_rows(
      parity_basic_metadata,
      parity_org_metadata,
      parity_may_metadata,
      parity_march_metadata
    ),
    read_parity_metadata_exceptions(parity_metadata_exceptions_file)
  ) |>
    tar_target()
})
