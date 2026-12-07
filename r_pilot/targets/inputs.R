# Shared inputs: the release, the price index and wage limits, geography and
# occupation lookups, and the context objects the recode and wage functions
# receive. Reads from other files: years (basic.R), may_years (may.R),
# telework_parquet (basic.R).

inputs_targets <- tar_assign({
  release_file <- "../config/release.yml" |>
    tar_file()

  # only the version reaches the files: other release.yml edits rebuild nothing
  release_version <- read_release_version(release_file) |>
    tar_target(format = "rds")

  cpi_projection_file <- "../config/cpi_projection.yml" |>
    tar_file()

  # chained CPI-U (extended) from the realtalk package, plus the CBO
  # projection for the current year (R/wages/cpi.R). Package data isn't a file
  # targets can watch, so this always reruns (instantly); the wage stage
  # reruns only when the values change, e.g. after renv::update("realtalk").
  # With EPI_CPI_CUE=thorough set, tar_outdated() leaves it (and everything
  # after it) out, so it lists only what would really rebuild
  # (scripts/accept_release.R does this)
  cpi <- cpi_annual_fun(cpi_projection_file) |>
    tar_target(cue = tar_cue(mode = Sys.getenv("EPI_CPI_CUE", "always")))

  # stops the build if a year with wages (Basic/ORG, May) has no price index
  wage_bounds <- build_wage_bounds(cpi, c(years, may_years)) |>
    tar_target()

  geocodes_file <- file.path(basic_config$paths$suppdata, "state_geocodes.csv") |>
    tar_file()

  state_geocodes <- build_state_geocodes(geocodes_file) |>
    tar_target()

  mocc10_file <- "crosswalks/mocc10.csv" |>
    tar_file()

  mocc10_crosswalk <- read_mocc10_crosswalk(mocc10_file) |>
    tar_target()

  # docs availability set by hand: blank (Basic earnings variables) or a
  # later start than the data suggest (constant fills before a question
  # existed); also read by the notes (release.R)
  docs_overrides_file <- "docs_availability_overrides.csv" |>
    tar_file()

  # objects every recode function can take as arguments (see R/core/registry.R)
  recode_context <- list(
    reweight_years = basic_config$reweight_years,
    state_geocodes = state_geocodes,
    mocc10_crosswalk = mocc10_crosswalk,
    telework_files = telework_parquet
  ) |>
    tar_target(format = "rds")

  # the wage stage also needs the wage limits; kept apart from recode_context
  # so a price-index update reruns only the wage stage, not every recode
  extract_context <- c(recode_context, list(wage_bounds = wage_bounds)) |>
    tar_target(format = "rds")
})
