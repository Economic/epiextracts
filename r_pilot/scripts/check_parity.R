# Parity check: compare the 12 newest months with Stata's published files
# (until cutover). Run from r_pilot/ after tar_make(), or `make parity`:
#   Rscript scripts/check_parity.R                 the 12 newest months
#   Rscript scripts/check_parity.R basic 1994:1995 also these whole sample-years
# Compares Basic and ORG's months in the window (e.g. 2025m12-2026m11) and the
# latest March year if its March is in the window: values column by column, with
# parity_exceptions.csv and the wage limits both pipelines share, and labels,
# column order and data label, with parity_metadata_exceptions.csv. Earlier
# months were verified in full (the user, 2026-12-10: not worth the time and
# memory each release), and intended changes to them are no longer compared;
# warns (doesn't fail) if Stata's code changed since the last accepted
# release, since that could reach them. Writes reports/parity_values.csv and
# reports/parity_metadata.csv; exits with status 1 on any difference.
# A few minutes; about 2 GB of memory.
suppressMessages({
  source("packages.R")
  purrr::walk(list.files("R", pattern = "\\.R$", full.names = TRUE, recursive = TRUE), source)
})

# the pipeline's settings, as _targets.R reads them
config <- read_pipeline_config("../config/pipeline.yml")
release <- read_release_month("../config/release.yml")
latest_march <- read_latest_march("../config/release.yml")
configs <- list(
  basic = sample_config(config, "basic"),
  org = sample_config(config, "basic"),
  may = sample_config(config, "may"),
  march = sample_config(config, "march")
)
sample_years <- list(
  basic = pipeline_years(configs$basic, release),
  org = intersect(pipeline_years(configs$basic, release), 1979:release$latest_year),
  may = configs$may$may_years,
  march = seq(configs$march$march_first_year, latest_march)
)

# extra sample-years from the command line: <sample> <first:last or year>
args <- commandArgs(trailingOnly = TRUE)
extra <- NULL
if (length(args) > 0) {
  if (length(args) %% 2 != 0 || !all(args[c(TRUE, FALSE)] %in% names(sample_years))) {
    stop("usage: Rscript scripts/check_parity.R [<sample> <year or first:last>] ...", call. = FALSE)
  }
  pairs <- matrix(args, ncol = 2, byrow = TRUE)
  extra <- purrr::map2(pairs[, 1], pairs[, 2], function(sample, years) {
    ends <- as.integer(strsplit(years, ":")[[1]])
    tibble::tibble(sample = sample, year = seq(ends[1], ends[length(ends)]))
  }) |>
    dplyr::bind_rows()
}

# the sample-years (and months) to compare
files <- parity_check_files(release, latest_march, sample_years, extra)
message("Comparing with Stata's published files:")
message(paste0(
  "  ",
  files$sample,
  " ",
  files$year,
  purrr::map_chr(files$months, ~ if (is.null(.x)) "" else paste0(" months ", paste(range(.x), collapse = "-"))),
  " (",
  files$why,
  ")",
  collapse = "\n"
))

# Stata changes since the last accepted release could reach years not compared
if (file.exists("checks/release_manifest.csv")) {
  last_commit <- readr::read_csv("checks/release_manifest.csv", col_types = readr::cols(.default = "c"))$commit[1]
  changes <- stata_code_changes(last_commit)
  if (length(changes) > 0) {
    message(
      "\nWarning: Stata's code changed since the last accepted release (commit ",
      last_commit,
      "). Earlier years aren't compared; if the change reaches them, check those years too",
      " (e.g. Rscript scripts/check_parity.R basic 1994:2025):\n",
      paste0("  ", utils::head(changes, 20), collapse = "\n")
    )
  }
} else {
  message("\n(No accepted release yet, so Stata's code isn't checked for changes.)")
}

# what the comparisons need: registry slices, labels, exceptions, both wage limits
registry <- read_registry("variables.csv")
cpi_projection_file <- "../config/cpi_projection.yml"
wage_years <- c(sample_years$basic, sample_years$may)
ctx <- list(
  release = release,
  configs = configs,
  content_dir = file.path(config$paths$cache, "files"),
  # the published years are read into temporary parquet files here
  tmp_dir = fs::dir_create(tempfile("parity_")),
  parity_registry = registry_slice(registry, "parity"),
  files_registry = registry_slice(registry, "files"),
  value_labels = readr::read_csv("value_labels.csv", col_types = "cdc", trim_ws = FALSE),
  exceptions = read_parity_exceptions("parity_exceptions.csv"),
  # wages outside the limits both pipelines share aren't compared (R uses the
  # chained CPI-U, Stata the CPI-U-RS, until cutover)
  wage_bounds = shared_wage_bounds(
    build_wage_bounds(cpi_annual_fun(cpi_projection_file), wage_years),
    build_wage_bounds(cpi_u_rs_annual_fun(
      file.path(configs$basic$paths$suppdata, "cpiurs_extended.csv"),
      cpi_projection_file
    ))
  ),
  version = read_release_version("../config/release.yml")
)

# each sample-year, one at a time
results <- purrr::pmap(files, function(sample, year, months, why) {
  message("\n", sample, " ", year, "...")
  parity_compare_year(sample, year, ctx, months)
})
values <- dplyr::bind_rows(purrr::map(results, "values"))
metadata <- dplyr::bind_rows(purrr::map(results, "metadata"))
invisible(create_csv(values, file.path(config$paths$reports, "parity_values.csv")))
invisible(create_csv(metadata, file.path(config$paths$reports, "parity_metadata.csv")))
fs::dir_delete(ctx$tmp_dir)

# the verdict: any difference outside the exception lists fails
summary <- tryCatch(
  parity_gate(values, metadata, read_parity_metadata_exceptions("parity_metadata_exceptions.csv")),
  error = function(e) {
    message("\n", conditionMessage(e))
    quit(status = 1)
  }
)
message(
  "\nParity check passed: ",
  nrow(files),
  " files, ",
  format(sum(summary$rows_compared, na.rm = TRUE), big.mark = ","),
  " values compared, ",
  format(sum(summary$excepted_mismatches, na.rm = TRUE), big.mark = ","),
  " differences listed in parity_exceptions.csv, ",
  sum(!metadata$ok, na.rm = TRUE),
  " label differences listed in parity_metadata_exceptions.csv (reports/parity_*.csv)"
)
