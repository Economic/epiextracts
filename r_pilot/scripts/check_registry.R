# Registry pre-check: run before tar_make() after editing variables.csv,
# variable_functions.csv, sample_columns.csv or a recode function, to catch
# mistakes in seconds instead of an hour into a build. Run from r_pilot/:
#   Rscript scripts/check_registry.R
# Lists each problem (registry_precheck(), R/core/precheck.R) and exits with
# status 1 if there are any. Reads only the cached raw files' schemas.
suppressMessages({
  source("packages.R")
  purrr::walk(list.files("R", pattern = "\\.R$", full.names = TRUE, recursive = TRUE), source)
})

# read_registry() itself stops on an unknown variable or a missing source row
registry <- tryCatch(read_registry("variables.csv"), error = function(e) {
  message("Registry problem: ", conditionMessage(e))
  quit(status = 1)
})

# raw columns from the cache, if a build has made one
config <- read_pipeline_config("../config/pipeline.yml")
cache_dir <- config$paths$cache
source_columns <- cached_source_columns(cache_dir)
if (is.null(source_columns)) {
  message("No raw cache yet (", cache_dir, "/raw): raw columns not checked")
}

problems <- registry_precheck(
  registry,
  source_columns,
  shortdesc_dir = "../code/docs/descriptions/shortdesc"
)

# one line per problem, grouped by check
if (nrow(problems) == 0) {
  message("Registry pre-check: no problems")
} else {
  purrr::iwalk(split(problems, problems$check), function(rows, check) {
    message(check, ":")
    message(paste0(
      "  ",
      rows$variable,
      dplyr::if_else(is.na(rows$source), "", paste0(" (", rows$source, ")")),
      ": ",
      rows$detail,
      collapse = "\n"
    ))
  })
  quit(status = 1)
}
