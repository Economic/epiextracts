# Load the pipeline's packages and functions; tests run from tests/testthat/.
pilot_dir <- normalizePath("../..")
repo_dir <- dirname(pilot_dir)

suppressMessages(source(file.path(pilot_dir, "packages.R")))
purrr::walk(
  list.files(file.path(pilot_dir, "R"), pattern = "\\.R$", full.names = TRUE, recursive = TRUE),
  source
)

registry <- read_registry(file.path(pilot_dir, "variables.csv"))
recode_functions <- registry_functions(registry)
value_labels <- readr::read_csv(
  file.path(pilot_dir, "value_labels.csv"),
  col_types = "cdc",
  trim_ws = FALSE
)
config <- read_pipeline_config(file.path(repo_dir, "config/pipeline.yml"))
