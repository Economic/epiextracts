# Price index: one source for the pipeline's wage limits, the wage-limit
# table on the docs site and the deflated figure data.
#
# From 2026-11-23 the index is the chained CPI-U (C-CPI-U), extended before
# 2000 with CPI-U-RS, from EPI's realtalk package. Stata (until cutover) still
# uses CPI-U-RS from suppdata/cpiurs_extended.csv; cpi_u_rs_annual_fun()
# rebuilds Stata's limits so the parity gate can tell the two apart.

#' Annual price index: realtalk's extended C-CPI-U for every year it has,
#' then any later year projected with CBO's CPI-U growth
#' (config/cpi_projection.yml). Only the current, partial year is projected:
#' a year's annual C-CPI-U is out (January) before its December CPS data.
cpi_annual_fun <- function(projection_file) {
  cpi <- realtalk::c_cpi_u_extended_annual |>
    dplyr::transmute(year = as.integer(year), price_index = c_cpi_u_extended) |>
    dplyr::filter(!is.na(price_index))
  project_cpi_fun(cpi, projection_file)
}

#' Stata's index until cutover: CPI-U-RS from the CSV, projected the same way
#' (create_extracts.ado). Used only to rebuild Stata's wage limits for parity.
cpi_u_rs_annual_fun <- function(cpi_file, projection_file) {
  readr::read_csv(cpi_file, show_col_types = FALSE) |>
    dplyr::transmute(year = as.integer(year), price_index = cpiurs_extended) |>
    project_cpi_fun(projection_file)
}

#' Extend an annual index past its last actual year: each projected year
#' grows from the year before by CBO's CPI-U growth. Rounded to 0.1 as
#' create_extracts.ado does.
project_cpi_fun <- function(cpi, projection_file) {
  cbo <- unlist(yaml::read_yaml(projection_file)$cbo_cpi_u)
  for (y in sort(as.integer(names(cbo)))) {
    prev <- as.character(y - 1)
    # only years after the last actual value, and only with CBO levels for both years
    if (y > max(cpi$year) && prev %in% names(cbo) && (y - 1) %in% cpi$year) {
      projected <- cpi$price_index[cpi$year == y - 1] * cbo[[as.character(y)]] / cbo[[prev]]
      cpi <- dplyr::bind_rows(cpi, tibble::tibble(year = y, price_index = projected))
    }
  }
  dplyr::mutate(cpi, price_index = stata_round(price_index, 1))
}

#' Hourly wage trimming limits: $0.50 and $100 in 1989 dollars, by year.
#' Stops if a year being built has no index value (e.g. January data before
#' the year's CBO level is in config/cpi_projection.yml): without it the wage
#' limits would be missing and wages would go out untrimmed.
build_wage_bounds <- function(cpi, years = integer()) {
  # every year with wages needs a limit
  missing_years <- setdiff(years, cpi$year)
  if (length(missing_years) > 0) {
    stop("No price index for ", paste(missing_years, collapse = ", "),
         ": add the year's CBO CPI-U level to config/cpi_projection.yml ",
         "(or update realtalk once the year's C-CPI-U is out)", call. = FALSE)
  }
  cpibase <- cpi$price_index[cpi$year == 1989]
  dplyr::transmute(
    cpi,
    year,
    wage_lower = stata_round(0.50 * price_index / cpibase, 2),
    wage_upper = stata_round(100 * price_index / cpibase, 2)
  )
}

#' The wage limits both pipelines agree on, per year: the higher lower limit
#' and the lower upper limit. The parity gate sets aside wages outside them,
#' since only one pipeline trims those (until cutover).
shared_wage_bounds <- function(wage_bounds, reference_bounds) {
  dplyr::inner_join(wage_bounds, reference_bounds, by = "year", suffix = c("", "_ref")) |>
    dplyr::transmute(year, lower = pmax(wage_lower, wage_lower_ref), upper = pmin(wage_upper, wage_upper_ref))
}

#' The wage-limit table for the docs site (website/methodology/wagevariables.qmd).
write_wage_limits <- function(cpi, wage_bounds, docs_dir) {
  dir.create(docs_dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(docs_dir, "wage_limits.csv")
  dplyr::inner_join(cpi, wage_bounds, by = "year") |>
    dplyr::filter(year >= 1962) |>
    readr::write_csv(path)
  path
}
