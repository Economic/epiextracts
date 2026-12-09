# Census Basic and ORG recodes (1994+): labor force status, class of worker,
# union, unemployment, work status, hours and telework. These are the census_basic source in variable_functions.csv, split by
# topic across recode/census_basic/; each function's arguments are the
# columns it reads (see R/core/registry.R). Variables every source computes
# alike are in recode/all_sources/.

# --- lfstat, Census era Basic Monthly 1998+ --------------------------------
recode_lfstat <- function(pemlr) {
  pemlr <- as.numeric(pemlr)
  dplyr::case_when(
    pemlr >= 1 & pemlr <= 2 ~ 1, # employed
    pemlr >= 3 & pemlr <= 4 ~ 2, # unemployed
    pemlr >= 5 & pemlr <= 7 ~ 3, # NILF
    TRUE ~ NA_real_
  )
}

# --- unmem/uncov/union, 1994+, ORG-supplement questions (earnerinfo==1) -----
# IMPORTANT: dplyr::if_else()'s default NA-propagation does NOT match Stata's
# `replace x = y if cond` (which leaves x unchanged when cond is missing/false)
# -- every sequential replace-if here MUST pass missing = <current value>,
# or NA condition values silently corrupt rows instead of leaving them as-is.
recode_unmem <- function(peernlab) {
  dplyr::case_when(peernlab == 2 ~ 0, peernlab == 1 ~ 1, TRUE ~ NA_real_)
}

recode_uncov <- function(peerncov) {
  dplyr::case_when(peerncov == 2 ~ 0, peerncov == 1 ~ 1, TRUE ~ NA_real_)
}

# --- pubsec, 1994+ ---------------------------------------------------------
# Notes:
# - Different definitions/universes CPS Basic: 1976-1988, 1989-1993, 1994-present
# - 1994-present: For first job only
recode_pubsec <- function(peio1cow) {
  pubsec <- dplyr::case_when(peio1cow >= 1 & !is.na(peio1cow) ~ 0, TRUE ~ NA_real_)
  dplyr::if_else(peio1cow >= 1 & peio1cow <= 3, 1, pubsec, missing = pubsec)
}

# --- labor force detail ----------------------------------------------------
# raw codes kept as-is; only "not in universe" (-1) is set missing
drop_niu <- function(x) {
  x <- as.numeric(x)
  dplyr::if_else(x == -1, NA_real_, x)
}
recode_dlfstat <- function(pemlr) drop_niu(pemlr)
recode_emphrs <- function(premphrs) drop_niu(premphrs)
recode_whyabsent <- function(peabsrsn) drop_niu(peabsrsn)
recode_whyunemp <- function(pruntype) drop_niu(pruntype)

# --- job changes and multiple jobs -----------------------------------------
recode_samejob <- function(puiodp1) yes_no(puiodp1)
# Notes:
# - Universe = employed or unemployed
recode_multjobs <- function(pemjot) yes_no(pemjot)

# employed people have at least one job; pemjnum counts jobs for multiple job holders
# Notes:
# - Universe = employed for one job, labor force for 2+ numjobs
# - Top-code: 4 = four or more jobs
recode_numjobs <- function(emp, pemjnum) {
  numjobs <- dplyr::if_else(emp == 1, 1, NA_real_, missing = NA_real_)
  stata_replace(numjobs, pemjnum %in% 2:4, pemjnum)
}

# --- class of worker --------------------------------------------------------
# indicators are 0 for anyone with a class of worker, 1 for the matching class
class_indicator <- function(peio1cow, class) {
  has_class <- !is.na(peio1cow) & peio1cow >= 1
  dplyr::case_when(peio1cow == class ~ 1, has_class ~ 0, TRUE ~ NA_real_)
}
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_pubfed <- function(peio1cow) class_indicator(peio1cow, 1)
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_pubst <- function(peio1cow) class_indicator(peio1cow, 2)
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_publoc <- function(peio1cow) class_indicator(peio1cow, 3)
# Notes:
# - 1994-present: For first job
# - Universe: Class of worker assigned (not necessarily employed)
# - Different definitions/universes: 1989-1993, 1994-present
recode_selfinc <- function(peio1cow) class_indicator(peio1cow, 6)
# Notes:
# - 1994-present: For first job
# - Universe: Class of worker assigned (not necessarily employed)
# - Different definitions/universes: 1973-1988, 1989-1993, 1994-present
recode_selfemp <- function(peio1cow) class_indicator(peio1cow, 7)

recode_cow1 <- function(peio1cow) dplyr::if_else(peio1cow <= 0, NA_real_, as.numeric(peio1cow))
recode_cow2 <- function(peio2cow) dplyr::if_else(peio2cow <= 0, NA_real_, as.numeric(peio2cow))

# --- unemployment durations -------------------------------------------------
recode_unempdur <- function(prunedur) nonnegative(prunedur)
# Notes:
# - Definition/universe changes: 1973-1988, 1989-1993, 1994-present
recode_lookdur <- function(pelkdur) nonnegative(pelkdur)

# --- discwork: everyone 0 unless discouraged ---------------------------------
recode_discwork <- function(prdisc) dplyr::if_else(prdisc %in% c(1, 2), 1, 0)

# --- part-time and work status ---------------------------------------------
# ptecon covers work statuses 2-10; 3 and 6 are part-time for economic reasons
# Notes:
# - Universe = those usually FT or usually PT
# - Definition/universe change 1989-1993, 1994-present
recode_ptecon <- function(prwkstat) {
  dplyr::case_when(
    prwkstat %in% c(3, 6) ~ 1,
    prwkstat >= 2 & prwkstat <= 10 ~ 0,
    TRUE ~ NA_real_
  )
}
recode_ftptstat <- function(prwkstat) dplyr::if_else(prwkstat <= 0, NA_real_, as.numeric(prwkstat))

# --- hours ------------------------------------------------------------------
recode_hoursu2 <- function(pehrusl2) nonnegative(pehrusl2)
recode_hoursut <- function(pehruslt) nonnegative(pehruslt)
recode_hourslw1 <- function(pehract1) nonnegative(pehract1)
recode_hourslw2 <- function(pehract2) nonnegative(pehract2)
# Notes:
# - Universe/definition changes 1973-1988, 1989-1993, 1994-present
# - Top-coding inconsistent across time
# - Top-code 1994-present: 198
recode_hourslwt <- function(pehractt) nonnegative(pehractt)

# --- hours vary -------------------------------------------------------------
# -4 is Census's "hours vary" code. The unguarded `>= 0` in Stata is true for
# missing, so missing raw hours count as "do not vary".
hours_vary <- function(hours) {
  dplyr::case_when(hours == -4 ~ 1, as_stata(hours) >= 0 ~ 0, TRUE ~ NA_real_)
}
recode_hoursvary <- function(pehrusl1) hours_vary(pehrusl1)
recode_hoursvary2 <- function(pehrusl2) hours_vary(pehrusl2)
recode_hoursvaryt <- function(pehruslt) hours_vary(pehruslt)

# --- telework ---------------------------------------------------------------
# 2022m10-2024m5 from the telework supplement (ptcovr1/ptcovr2, merged in
# read_raw_year()); the basic file carries pttlwk/pttlwkhr from 2024m6.
# January 2024: rotation month 5 households in the basic file reuse other
# households' qstnum, the supplement's only household id, so their answers
# can't be matched (1,775 of 5,349 at work unmatched, the rest ambiguous):
# missing for them (fixed 2026-12-09)
telework_unmatched <- function(year, month, hrmis) ym(year, month) == ym(2024, 1) & hrmis %in% 5

# Notes:
# - Universe restricted to employed at work
recode_telework <- function(year, month, ptcovr1, pttlwk, hrmis) {
  date <- ym(year, month)
  telework <- dplyr::case_when(
    # January 2024 rotation month 5: the supplement can't be matched
    telework_unmatched(year, month, hrmis) ~ NA_real_,
    date >= ym(2022, 10) & date <= ym(2024, 5) ~ as.numeric(ptcovr1),
    date >= ym(2024, 6) ~ as.numeric(pttlwk),
    TRUE ~ NA_real_
  )
  telework <- dplyr::if_else(telework == 2, 0, telework)
  nonnegative(telework)
}
# Notes:
# - Universe restricted to employed at work
recode_hourslwtw <- function(year, month, ptcovr2, pttlwkhr, hrmis) {
  date <- ym(year, month)
  hours <- dplyr::case_when(
    # January 2024 rotation month 5: the supplement can't be matched
    telework_unmatched(year, month, hrmis) ~ NA_real_,
    date >= ym(2022, 10) & date <= ym(2024, 5) ~ as.numeric(ptcovr2),
    date >= ym(2024, 6) ~ as.numeric(pttlwkhr),
    TRUE ~ NA_real_
  )
  # top-coded at 99, as its label (99+) and the other hours variables say;
  # the supplement's ptcovr2 reaches 100 (fixed 2026-11-25)
  pmin(nonnegative(hours), 99)
}
