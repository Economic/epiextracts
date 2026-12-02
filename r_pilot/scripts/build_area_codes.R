# Build checks/area_codes.csv, the valid area codes for the area-codes gate
# (validate_area_codes): every metro/micro area (CBSA) and New England city
# and town area (NECTA) code, and every state + county code pair, in Census's
# TIGER cartographic files for the vintages below (via tigris). Codes the CPS
# used that these lists lack (old definitions) go in
# checks/area_codes_extra.csv by hand, with the reason.
#
# Run from the repository root, not r_pilot/ (tigris and sf are in the main R
# library, as for the website's maps, not in r_pilot's renv library) when
# Census publishes new definitions (add the vintage below), then commit the CSV:
#   Rscript r_pilot/scripts/build_area_codes.R
options(tigris_use_cache = TRUE)

# TIGER years: CBSA 2010 = December 2009 definitions, 2013/2015 = 2013, 2018,
# 2020 = 2018, 2023 = 2023; NECTAs exist only from 2013; counties from 2000
cbsa_vintages <- c(2010, 2013, 2015, 2018, 2020, 2023)
necta_vintages <- c(2013, 2015, 2018, 2020, 2021)
county_vintages <- c(2000, 2010, 2013, 2020, 2023)

# the first column whose name matches (names differ between vintages)
column_fun <- function(d, pattern) {
  name <- grep(pattern, names(d), value = TRUE)[1]
  if (is.na(name)) {
    stop("no column matching ", pattern, " in: ", paste(names(d), collapse = " "))
  }
  d[[name]]
}

# one vintage of a tigris layer, without the shapes
layer_fun <- function(layer, year, ...) {
  sf::st_drop_geometry(layer(year = year, progress_bar = FALSE, ...))
}

# metro and New England areas: code, name, vintage
areas <- dplyr::bind_rows(
  purrr::map(cbsa_vintages, function(y) {
    d <- layer_fun(tigris::core_based_statistical_areas, y, cb = TRUE)
    tibble::tibble(
      code = as.numeric(column_fun(d, "^(CBSAFP|CBSA$|GEOID)")),
      name = column_fun(d, "^NAME"),
      source = "CBSA",
      vintage = y
    )
  }),
  purrr::map(necta_vintages, function(y) {
    d <- layer_fun(tigris::new_england, y, type = "necta")
    tibble::tibble(
      code = as.numeric(column_fun(d, "^(NECTAFP|NECTA$|GEOID)")),
      name = column_fun(d, "^NAME"),
      source = "NECTA",
      vintage = y
    )
  })
) |>
  dplyr::mutate(variable = "cbsafips", statefips = NA_real_)

# counties: state + county code pairs
counties <- purrr::map(county_vintages, function(y) {
  d <- layer_fun(tigris::counties, y, cb = TRUE)
  tibble::tibble(
    statefips = as.numeric(column_fun(d, "^(STATEFP|STATE$)")),
    code = as.numeric(column_fun(d, "^(COUNTYFP|COUNTY$)")),
    name = column_fun(d, "^NAME"),
    source = "county",
    vintage = y
  )
}) |>
  dplyr::bind_rows() |>
  dplyr::mutate(variable = "countyfips")

# one row per code, with the latest name and every vintage listing it
dplyr::bind_rows(areas, counties) |>
  dplyr::arrange(variable, statefips, code, dplyr::desc(vintage)) |>
  dplyr::summarise(
    name = dplyr::first(name),
    source = dplyr::first(source),
    vintages = paste(sort(unique(vintage)), collapse = " "),
    .by = c(variable, statefips, code)
  ) |>
  readr::write_csv("r_pilot/checks/area_codes.csv", na = "")
