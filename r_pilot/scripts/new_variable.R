# Scaffold a new variable: adds its rows to variables.csv,
# variable_functions.csv, sample_columns.csv (March), value_labels.csv and
# parity_metadata_exceptions.csv, a recode function stub per source, a test
# stub and the website short description. Run from r_pilot/:
#   Rscript scripts/new_variable.R <variable> --label "..." --group <group>
#     --samples <samples> --after <variable> [options]
# Required:
#   --label     variable label (at most 80 characters)
#   --group     website group: demographics, education, employment, hours,
#               income, indocc, geography, id or weights
#   --samples   basic;org;may, basic;org;may;march or march
#   --after     the variable it follows in the column order
# Options:
#   --family    registry family (default from the group: employment -> labor
#               force, indocc -> industry, id -> ids, others the same name)
#   --sources   comma-separated sources with data (default: census_basic for
#               Basic/ORG/May, plus census_march when in March; census_march
#               for March only). Others get missing values.
#   --raw       the raw column the stubs read (Unicon stubs get u_<raw>,
#               Census March m_<raw>)
#   --labels    value labels, e.g. "0=Not enrolled;1=Enrolled"
#   --type      Stata storage type: integer (default) or none (float/string)
#   --tolerance parity tolerance (default 0; 0.01 for Stata float columns)
#   --stage     basic (default) or wages
#   --no-parity don't add "new column" parity exceptions
#   --dry-run   list the files it would change, change nothing
# Then: write the functions and the description, run
# Rscript scripts/check_registry.R and scripts/preview_variable.R, then tar_make().
# In the console: new_variable() (R/core/scaffold.R) after targets::tar_load_globals().
suppressMessages({
  source("packages.R")
  purrr::walk(list.files("R", pattern = "\\.R$", full.names = TRUE, recursive = TRUE), source)
})

# arguments: the variable, then --key value pairs and flags
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1 || startsWith(args[1], "--")) {
  stop("usage: Rscript scripts/new_variable.R <variable> --label ... --group ... --samples ... --after ...")
}
flags <- c("--no-parity", "--dry-run")
opts <- list()
i <- 2
while (i <= length(args)) {
  key <- sub("^--", "", args[i])
  if (args[i] %in% flags) {
    opts[[key]] <- TRUE
    i <- i + 1
  } else {
    opts[[key]] <- args[i + 1]
    i <- i + 2
  }
}
for (required in c("label", "group", "samples", "after")) {
  if (is.null(opts[[required]])) stop("--", required, " is required")
}

# value labels "0=No;1=Yes" as a named vector
labels <- character(0)
if (!is.null(opts$labels)) {
  pairs <- strsplit(strsplit(opts$labels, ";")[[1]], "=")
  labels <- purrr::set_names(purrr::map_chr(pairs, 2), purrr::map_chr(pairs, 1))
}

# the same function the console uses (R/core/scaffold.R), which fills the defaults
new_variable(
  args[1],
  label = opts$label,
  group = opts$group,
  samples = opts$samples,
  after = opts$after,
  sources = if (!is.null(opts$sources)) strsplit(opts$sources, ",")[[1]],
  raw = opts$raw,
  labels = labels,
  family = opts$family,
  stata_type = if (identical(opts$type, "none")) NA else (opts$type %||% "integer"),
  tolerance = opts$tolerance %||% 0,
  stage = opts$stage %||% "basic",
  parity = !isTRUE(opts[["no-parity"]]) && file.exists("scripts/check_parity.R"),
  dry_run = isTRUE(opts[["dry-run"]])
)
