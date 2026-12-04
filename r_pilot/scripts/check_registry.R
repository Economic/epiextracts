# Registry pre-check: run before tar_make() after editing variables.csv,
# variable_functions.csv, sample_columns.csv or a recode function, to catch
# mistakes in seconds instead of an hour into a build. Run from r_pilot/:
#   Rscript scripts/check_registry.R
# or in the console (after targets::tar_load_globals()): check_registry().
# Lists each problem (registry_precheck(), R/core/precheck.R) and exits with
# status 1 if there are any. Reads only the cached raw files' schemas.
suppressMessages({
  source("packages.R")
  purrr::walk(list.files("R", pattern = "\\.R$", full.names = TRUE, recursive = TRUE), source)
})

# a registry that can't be read at all is a problem too
problems <- tryCatch(check_registry(), error = function(e) {
  message("Registry problem: ", conditionMessage(e))
  quit(status = 1)
})
if (nrow(problems) > 0) {
  quit(status = 1)
}
