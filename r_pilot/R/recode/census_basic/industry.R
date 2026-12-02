# Census Basic and ORG recodes (1994+): the industry and occupation codes and
# Census's 2003+ recodes. These are the census_basic source in variable_functions.csv, split by
# topic across recode/census_basic/; each function's arguments are the
# columns it reads (see R/core/registry.R). Variables every source computes
# alike are in recode/all_sources/.
# The classifications computed from indcode and occcode are in
# recode/all_sources/industry_occupation.R.

# --- indcode (generate_indcode.do), 1994+ ----------------------------------
recode_indcode <- function(peio1icd) {
  indcode <- as.numeric(peio1icd)
  dplyr::if_else(indcode < 0, NA_real_, indcode)
}

# --- occcode (generate_occcode.do): peio1ocd, renamed ptio1ocd from 2021m3 --
recode_occcode <- function(year, month, peio1ocd, ptio1ocd) {
  occcode <- dplyr::if_else(
    ym(year, month) <= ym(2021, 2),
    as.numeric(peio1ocd),
    as.numeric(ptio1ocd)
  )
  dplyr::if_else(occcode < 1, NA_real_, occcode)
}

# --- Census industry/occupation recodes, 2003+ (generate_dind03/mind03/docc03/mocc03.do)
# Notes:
# - Detailed industry recode by Census, consistent for 2003-present
recode_dind03 <- function(prdtind1, year) {
  nonnegative(dplyr::if_else(year >= 2003, as.numeric(prdtind1), NA_real_))
}
# Notes:
# - Major industry recode by Census, consistent for 2003-present
recode_mind03 <- function(prmjind1, year) {
  nonnegative(dplyr::if_else(year >= 2003, as.numeric(prmjind1), NA_real_))
}
# Notes:
# - Detailed occupation recode by Census, consistent for 2003-present
recode_docc03 <- function(prdtocc1, year) {
  nonnegative(dplyr::if_else(year >= 2003, as.numeric(prdtocc1), NA_real_))
}
# Notes:
# - Major occupation recode by Census, consistent for 2003-present
recode_mocc03 <- function(prmjocc1, year) {
  nonnegative(dplyr::if_else(year >= 2003, as.numeric(prmjocc1), NA_real_))
}
