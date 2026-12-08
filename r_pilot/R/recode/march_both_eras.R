# March (ASEC) functions both eras call: recodes of variables already
# recoded, and helpers for the census_march and unicon_march recodes
# (recode/census_march.R, recode/unicon_march.R). Each March year is one
# era, so a function that differs by era branches on the file's year.
# Comparisons with no `~= .` guard in the scripts use as_stata() (missing is
# larger than any number in Stata).

# --- weights ----------------------------------------------------------------

# the largest value of x among a group's rows where `where` holds (missing if
# none), for every row: Stata's bysort g: egen max(cond(where, x, .))
group_max_where <- function(x, where, group) {
  value <- dplyr::if_else(where %in% TRUE, x, NA_real_)
  out <- stats::ave(value, group, FUN = function(v) {
    if (all(is.na(v))) NA_real_ else max(v, na.rm = TRUE)
  })
  as.numeric(out)
}

# family weight from the reference person (first person if none), unrelated
# individuals keeping their own
reference_person_weight <- function(asecwgt, family, is_reference, is_unrelated) {
  reference <- group_max_where(asecwgt, is_reference, family)
  first <- stats::ave(asecwgt, family, FUN = function(v) v[1])
  weight <- dplyr::coalesce(reference, first)
  dplyr::if_else(is_unrelated %in% TRUE, asecwgt, weight)
}

# --- demographics -------------------------------------------------------------

recode_citizen_march <- function(citistat) {
  dplyr::case_when(citistat == 5 ~ 0, citistat >= 1 & citistat <= 4 ~ 1, TRUE ~ NA_real_)
}

# --- hours and earnings -----------------------------------------------------
# earnings questions from 1979

# Usual hours (ernush, then a_uslhrs). Before 2016 the item stores "not in
# universe" and, in most years, "hours vary" as 0, so 0 is missing there
# (decided 2026-12-08); from 2016 Census codes them -1 and -4, and a 0 is an
# answer, as in Basic.
march_usual_hours <- function(hours, year) {
  hours <- nonnegative(hours)
  # a 0 before 2016 can't be told apart from not asked or hours vary
  dplyr::if_else(year < 2016 & hours %in% 0, NA_real_, hours)
}

# Hours vary: 1 for -4, 0 for a number of hours, missing otherwise. Only the
# years with a -4 code (1998-2001, 2016 on) can tell: the others are missing
# (they were 0 for everyone, decided 2026-12-08).
march_hours_vary_years <- function(year) year %in% 1998:2001 | year >= 2016

march_hours_vary <- function(hours, year) {
  vary <- dplyr::if_else(!is.na(march_usual_hours(hours, year)), 0, NA_real_)
  vary <- stata_replace(vary, hours == -4, 1)
  # years whose item has no hours-vary code
  dplyr::if_else(march_hours_vary_years(year), vary, NA_real_)
}

# hourly rate allocated, for positive rates: ahours (from 1976), then aphrs
# (1998-2006), a1hrs (2007-2010), axhrs (2011 on). The flag is coded 1 for
# allocated through 1987 and 4 from 1988 (0 = not allocated throughout);
# Stata counted only 1, so a_earnhour was 0 for everyone from 1988 (fixed
# 2026-11-23, DEVIATIONS.md)
march_allocated <- function(amount, flag) {
  positive <- !is.na(amount) & amount > 0
  dplyr::if_else(positive, dplyr::if_else(flag %in% c(1, 4), 1, 0), NA_real_)
}

# --- family -----------------------------------------------------------------
#' family income in 14 categories: hfminc in 1988 and 1990-1997 (none in
#' 1989), h_faminc 1998-2004 (codes 0-10 up one, 11-12 into 12); hufaminc
#' 2005-2009 and hefaminc 2010-2018 (12-13 into 12, above down one); from 2019
#' family income (ftot_r) grouped into the same categories. Negative raw
#' codes (h_faminc -1 in 2000-2001, hufaminc -1/-2/-3 in 2005-2009: not in
#' universe, refused, don't know) are missing; Stata passed them through as
#' i_faminc 0 and -1 to -3 (fixed 2026-11-25).
march_faminc_old <- function(x) {
  dplyr::case_when(
    x < 0 ~ NA_real_,
    x <= 10 ~ x + 1,
    x >= 11 & x <= 12 ~ 12,
    x >= 13 & x < 19 ~ as.numeric(x),
    TRUE ~ NA_real_
  )
}

# --- industry and occupation ------------------------------------------------
# Unicon ind: 1962 code 44 and 1963-1967 codes 45 and 99 are armed forces or
# not in universe; 0 is missing from 1968

#' Major industry. 1962-1970 March files have their own industry codes:
#' 1962 and 1963-1967 one-or-two-digit groups, 1968-1970 1960 Census codes.
#' From 1971, Basic's rules (recode_mind16()).
# Notes:
# - Major industry classification, consistent for 1973-present
recode_mind16_march <- function(indcode, year) {
  yr <- unique(year)
  if (yr >= 1971) {
    return(recode_mind16(indcode, year))
  }
  if (yr == 1962) {
    return(dplyr::case_when(
      indcode >= 0 & indcode <= 2 ~ 1,
      indcode == 3 ~ 2,
      indcode >= 4 & indcode <= 14 ~ 3,
      indcode >= 15 & indcode <= 20 ~ 4,
      indcode >= 21 & indcode <= 22 ~ 5,
      indcode >= 23 & indcode <= 24 ~ 6,
      indcode == 25 ~ 7,
      indcode == 27 ~ 8,
      (indcode >= 28 & indcode <= 31) | indcode == 39 ~ 9,
      indcode >= 32 & indcode <= 33 ~ 10,
      indcode %in% c(26, 34) ~ 11,
      indcode == 36 ~ 12,
      indcode == 35 ~ 13,
      indcode == 38 ~ 14,
      indcode == 37 ~ 15,
      indcode >= 40 & indcode <= 43 ~ 16,
      TRUE ~ NA_real_
    ))
  }
  if (yr <= 1967) {
    # mostly 1962's codes plus one, but durable goods run to 16
    return(dplyr::case_when(
      indcode >= 1 & indcode <= 3 ~ 1,
      indcode == 4 ~ 2,
      indcode >= 5 & indcode <= 16 ~ 3,
      indcode >= 17 & indcode <= 21 ~ 4,
      indcode >= 22 & indcode <= 23 ~ 5,
      indcode >= 24 & indcode <= 25 ~ 6,
      indcode == 26 ~ 7,
      indcode == 28 ~ 8,
      (indcode >= 29 & indcode <= 32) | indcode == 40 ~ 9,
      indcode >= 33 & indcode <= 34 ~ 10,
      indcode %in% c(27, 35) ~ 11,
      indcode == 37 ~ 12,
      indcode == 36 ~ 13,
      indcode == 39 ~ 14,
      indcode == 38 ~ 15,
      indcode >= 41 & indcode <= 44 ~ 16,
      TRUE ~ NA_real_
    ))
  }
  dplyr::case_when(
    indcode %in% 16:18 | (indcode >= 126 & indcode <= 156) ~ 1,
    indcode == 196 ~ 2,
    indcode >= 206 & indcode <= 296 ~ 3,
    indcode >= 306 & indcode <= 459 ~ 4,
    indcode >= 506 & indcode <= 526 ~ 5,
    (indcode >= 536 & indcode <= 539) | (indcode >= 567 & indcode <= 579) ~ 6,
    indcode >= 606 & indcode <= 629 ~ 7,
    (indcode >= 636 & indcode <= 658) | (indcode >= 666 & indcode <= 696) ~ 8,
    (indcode >= 706 & indcode <= 736) |
      (indcode >= 806 & indcode <= 809) |
      indcode == 869 |
      (indcode >= 888 & indcode <= 898) ~ 9,
    indcode == 816 | (indcode >= 826 & indcode <= 839) ~ 10,
    indcode == 659 | (indcode >= 846 & indcode <= 849) ~ 11,
    indcode == 868 ~ 12,
    indcode == 867 ~ 13,
    indcode == 876 ~ 14,
    indcode == 879 ~ 15,
    indcode >= 906 & indcode <= 936 ~ 16,
    TRUE ~ NA_real_
  )
}

# --- income -----------------------------------------------------------------
# Amounts as the files carry them, from the year each first appears

march_income_universe <- function(x, age, year) {
  youngest <- dplyr::if_else(year < 1980, 14, 15)
  # missing age is not below the cutoff in Stata
  dplyr::if_else(!is.na(age) & age < youngest, NA_real_, as.numeric(x))
}

# --- annual work -------------------------------------------------------------
# usual weekly hours last year from 1976; 0 is missing

march_weeks <- function(weeks) dplyr::if_else(weeks >= 1 & weeks <= 52, as.numeric(weeks), NA_real_)
march_weeks_interval <- function(weeks) {
  dplyr::case_when(
    weeks >= 1 & weeks <= 13 ~ 1,
    weeks >= 14 & weeks <= 26 ~ 2,
    weeks >= 27 & weeks <= 39 ~ 3,
    weeks >= 40 & weeks <= 47 ~ 4,
    weeks >= 48 & weeks <= 49 ~ 5,
    weeks >= 50 & weeks <= 52 ~ 6,
    TRUE ~ NA_real_
  )
}

# --- health insurance -------------------------------------------------------
# Census and Unicon code coverage items 1 yes, 2 no (0 not in universe).
# The hicovly* "any coverage" series are Stata logical expressions: 1 when
# any listed item is 1, otherwise 0 (missing items count as not covered).
any_yes <- function(...) as.numeric(purrr::reduce(purrr::map(list(...), ~ .x %in% 1), `|`))
# 0/1 only within the given years, else missing
march_window <- function(x, year, from, to = Inf) {
  dplyr::if_else(year >= from & year <= to, x, NA_real_)
}

march_other_coverage <- function(champ, hiihsly) {
  other <- rep(NA_real_, length(champ))
  other <- stata_replace(other, champ == 1 | hiihsly == 1, 1)
  stata_replace(other, champ == 2 & hiihsly == 0, 0)
}

march_premium <- function(x) dplyr::case_when(x %in% 1:2 ~ 1, x == 3 ~ 0, TRUE ~ NA_real_)

# --- housing and family -------------------------------------------------------

# detailed household type from 1976: codes 3-4 combined, higher codes down one
march_hhtype_detail <- function(x) {
  dplyr::case_when(x < 3 ~ as.numeric(x), x %in% 3:4 ~ 3, x > 4 ~ x - 1, TRUE ~ NA_real_)
}

# --- official poverty ---------------------------------------------------------

march_household <- function(hrhhid, hserial) paste(hrhhid, hserial)

# the primary family's value for its and its subfamilies' members in
# households with a related subfamily, else the row's own; poverty universe only
march_primary_family_value <- function(x, primary, members, rsubfam, offpovuniverse, household) {
  primary_value <- group_max_where(as.numeric(x), primary, household)
  value <- dplyr::if_else(offpovuniverse %in% 1 & rsubfam & members, primary_value, NA_real_)
  dplyr::if_else(offpovuniverse %in% 1 & is.na(value), as.numeric(x), value)
}

# below the threshold, from 1968, where both are known
# Notes:
# - Universe definition from 1980-present: all persons except for unrelated individuals under age
#   15
# - 2000-2001: differs from IPUMS OFFPOV, which uses related subfamilies' own thresholds (2000)
#   and codes a zero-income unrelated subfamily without a threshold as above poverty (2001); EPI
#   agrees with Census famlis and IPUMS POVERTY
recode_offpov_march <- function(offfaminc, offpovcut, offpovuniverse, year) {
  known <- year >= 1968 & offpovuniverse %in% 1 & !is.na(offfaminc) & !is.na(offpovcut)
  dplyr::if_else(known, as.numeric(offfaminc < offpovcut), NA_real_)
}

# below (0) or above (1) poverty, from 1968
# Notes:
# - Coding changes in 1975
# - Universe definition from 1968-1979: all persons except for unrelated individuals under age 14
# - Universe definition from 1968-1979: all persons except for unrelated individuals under age 15
recode_povrate_march <- function(povlev, year) {
  if (unique(year) < 1976) {
    return(march_window(povlev, year, 1968))
  }
  dplyr::case_when(povlev == 0 ~ 0, povlev > 0 ~ 1, TRUE ~ NA_real_)
}
