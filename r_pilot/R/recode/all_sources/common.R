# Recodes every data source uses alike: year and month from the file's date,
# and variables computed from ones already recoded (age from raw_age,
# emp/unemp/nilf from lfstat, union from unmem/uncov, statecensus/division/
# region from statefips), plus the placeholders for a variable a source
# doesn't have. Each function's arguments are the columns it reads (see
# R/core/registry.R).

# --- ids and dates (generate_year/month/hrhhid/hhid/personid/pulineno.do) --
# year and month come from the file's date, as in Stata (1994-1997 files only
# have a 2-digit hryear)
# Notes:
# - March CPS: year is the survey year, not the reference year; use year - 1 for the calendar
#   year referenced by prior-year variables (e.g., povrate, povlev, offpov)
recode_survey_year <- function(file_year) as.numeric(file_year)
recode_survey_month <- function(file_month) as.numeric(file_month)

# --- age (generate_age.do) --------------------------------------------------

recode_age <- function(raw_age) {
  age <- dplyr::if_else(raw_age < 0, NA_real_, raw_age) # missing if age < 0
  dplyr::if_else(age >= 80, 80, age) # top-code at 80 ("80+")
}

# --- emp (generate_emp.do) --------------------------------------------------
# Notes:
# - Universe: lfstat!=.
recode_emp <- function(lfstat) {
  dplyr::case_when(
    !is.na(lfstat) & lfstat == 1 ~ 1,
    !is.na(lfstat) ~ 0,
    TRUE ~ NA_real_
  )
}

# --- unmem/uncov/union (generate_unmem.do, generate_uncov.do,
# generate_union.do), 1994+, ORG-supplement questions (earnerinfo==1) -------
# IMPORTANT: dplyr::if_else()'s default NA-propagation does NOT match Stata's
# `replace x = y if cond` (which leaves x unchanged when cond is missing/false)
# -- every sequential replace-if here MUST pass missing = <current value>,
# or NA condition values silently corrupt rows instead of leaving them as-is.

# Notes:
# - Not defined when union coverage is missing
recode_union <- function(unmem, uncov) {
  union <- dplyr::case_when(!is.na(unmem) | !is.na(uncov) ~ 0, TRUE ~ NA_real_)
  union <- dplyr::if_else(unmem == 1, 1, union, missing = union)
  union <- dplyr::if_else(uncov == 1, 1, union, missing = union)
  union
}

# --- unemp/nilf (generate_unemp.do, generate_nilf.do) -----------------------
# Notes:
# - Universe: lfstat!=.
recode_unemp <- function(lfstat) dplyr::if_else(lfstat == 2, 1, 0)
# Notes:
# - Universe: lfstat!=.
recode_nilf <- function(lfstat) dplyr::if_else(lfstat == 3, 1, 0)

# --- statecensus/division/region lookup ------------------------------------

#' suppdata/state_geocodes.csv: state -> statecensus/division/region lookup.
#' Only the codes are needed; the names become value labels (value_labels.csv).
build_state_geocodes <- function(geocodes_file) {
  readr::read_csv(geocodes_file, show_col_types = FALSE) |>
    dplyr::select(statefips, statecensus, division, region)
}

# --- statecensus/division/region (generate_statefips.do merge) -----------
recode_statecensus <- function(statefips, state_geocodes) {
  state_geocodes$statecensus[match(statefips, state_geocodes$statefips)]
}
recode_division <- function(statefips, state_geocodes) {
  state_geocodes$division[match(statefips, state_geocodes$statefips)]
}
recode_region <- function(statefips, state_geocodes) {
  state_geocodes$region[match(statefips, state_geocodes$statefips)]
}

# --- placeholders -----------------------------------------------------------

# Stata's `gen x = .` with no Unicon branch: missing (string variables: "")
unicon_missing <- function(year) rep(NA_real_, length(year))
unicon_blank <- function(year) rep("", length(year))
