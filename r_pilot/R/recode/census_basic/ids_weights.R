# Census Basic and ORG recodes (1994+): identifiers, household and family
# structure, and weights. These are the census_basic source in variable_functions.csv, split by
# topic across recode/census_basic/; each function's arguments are the
# columns it reads (see R/core/registry.R). Variables every source computes
# alike are in recode/all_sources/.

# --- ids and dates ---------------------------------------------------------
# year and month come from the file's date, as in Stata (1994-1997 files only
# have a 2-digit hryear)

recode_hrhhid <- function(hrhhid) hrhhid
recode_pulineno <- function(pulineno) as.numeric(pulineno)

# hhid: qstnum from 1998. For 1994-1997 Stata numbers households within each
# month file with gegen group(year month gestfips hrhhid huhhnum hrsample
# hrsersuf): ids 1, 2, ... in sorted order of those parts (strings sorted
# bytewise, as Stata does).
recode_hhid <- function(qstnum, year, month, gestfips, hrhhid, huhhnum, hrsample, hrsersuf) {
  hhid <- as.numeric(qstnum)
  pre98 <- which(year <= 1997)
  if (length(pre98) > 0) {
    parts <- tibble::tibble(year, month, gestfips, hrhhid, huhhnum, hrsample, hrsersuf)[pre98, ]
    # group ids across all months in sorted order; groups of a month are contiguous
    group <- vctrs::vec_rank(parts, ties = "dense", incomplete = "na")
    month_start <- stats::ave(group, parts$year, parts$month, FUN = function(g) {
      min(g, na.rm = TRUE)
    })
    hhid[pre98] <- group - month_start + 1
  }
  hhid
}

# personid: occurnum from 1998; missing before (no person id in 1994-1997 files)
recode_personid <- function(occurnum) as.numeric(occurnum)

# --- raw household ids for joining back to Census files ---------------------
# Strings are "" where not available, as in Stata. hrhhid2 starts 2004m5; the
# other three end 2004m4.
recode_hrhhid2 <- function(hrhhid2, year, month) {
  dplyr::if_else(ym(year, month) >= ym(2004, 5), dplyr::coalesce(as.character(hrhhid2), ""), "")
}
recode_hrsample <- function(hrsample, year, month) {
  dplyr::if_else(ym(year, month) <= ym(2004, 4), dplyr::coalesce(as.character(hrsample), ""), "")
}
recode_hrsersuf <- function(hrsersuf, year, month) {
  dplyr::if_else(ym(year, month) <= ym(2004, 4), dplyr::coalesce(as.character(hrsersuf), ""), "")
}
recode_huhhnum <- function(huhhnum, year, month) in_window(huhhnum, year, month, to = c(2004, 4))

# Variables with no Census-era source (Unicon-only or May-only): always missing
# here (unicon_recnum, gradecom, gradehi, hoursumay, ind70/80, occ70/80).
recode_unavailable <- function(year) rep(NA_real_, length(year))

# --- household and family --------------------------------------------------
# raw -1 (blank: 2 people in 2005 for famid/famtype, 3 in 1994 for hhtype)
# is missing; Stata published -1 (fixed 2026-11-25)
recode_famid <- function(prfamnum) nonnegative(prfamnum)
recode_hhtype <- function(hrhtype) nonnegative(hrhtype)
recode_famtype <- function(prfamtyp) nonnegative(prfamtyp)

# self or proxy response: 1 self, 2 proxy, 3 both
recode_proxy <- function(puslfprx) {
  dplyr::if_else(puslfprx >= 1 & puslfprx <= 3, as.numeric(puslfprx), NA_real_)
}

# --- hhwgt/famwgt -----------------------------------------------------------
# The dictionaries already apply hwhhwgt's 4 implied decimals, except
# cpsbapr94 and cpsbjun95 (1994m4-1995m8), which read it unscaled.
# Notes:
# - Household weight, based on head of household
# - 2000-2002 CPS Basic: original (1990-based) weight; revised 2000-based person weights have no
#   family/household counterparts
recode_hhwgt <- function(hwhhwgt, year, month) {
  date <- ym(year, month)
  dplyr::if_else(date >= ym(1994, 4) & date <= ym(1995, 8), hwhhwgt / 10000, as.numeric(hwhhwgt))
}
# Notes:
# - Family weight, based on head of family
# - 2000-2002 CPS Basic: original (1990-based) weight; revised 2000-based person weights have no
#   family/household counterparts
recode_famwgt <- function(pwfmwgt) as.numeric(pwfmwgt)

# --- cmpwgt, 1998+ ----------------------------------------------------------
# Census-2000-based reweighted series (nwcmpwgt) supersedes pwcmpwgt for
# 2000-2002 only; nwcmpwgt is absent/NA outside that window by construction.
# Notes:
# - Sum to civilian, non-institutional population age >= 16 in each month
# - Use to replicate BLS statistics
recode_cmpwgt <- function(pwcmpwgt, nwcmpwgt, year, reweight_years) {
  cmpwgt <- dplyr::if_else(
    year %in% reweight_years,
    as.numeric(nwcmpwgt),
    as.numeric(pwcmpwgt)
  )
  dplyr::if_else(cmpwgt <= 0, NA_real_, cmpwgt)
}

# --- finalwgt, Census era Basic Monthly 1994+ ------------------------------
# Census-2000-based nwsswgt replaces pwsswgt in the reweight years.
# Notes:
# - Sum to civilian, non-institutional population in each month
recode_finalwgt <- function(pwsswgt, nwsswgt, year, reweight_years) {
  finalwgt <- dplyr::if_else(year %in% reweight_years, as.numeric(nwsswgt), as.numeric(pwsswgt))
  dplyr::if_else(finalwgt <= 0, NA_real_, finalwgt)
}

# --- basicwgt, Census era Basic Monthly 1994+ ------------------------------
# finalwgt through 1997, cmpwgt from 1998. Age floor uses the RAW
# (untopcoded) age variable, not the generated `age`.
# Notes:
# - Combination of finalwgt and pwcmpwgt, but defined only for age >= 16
recode_basicwgt <- function(cmpwgt, finalwgt, raw_age, year) {
  basicwgt <- dplyr::if_else(year <= 1997, finalwgt, cmpwgt)
  dplyr::if_else(raw_age < 16 | is.na(raw_age), NA_real_, basicwgt)
}

# --- minsamp, Census era Basic Monthly 1994+ -------------------------------
recode_minsamp <- function(hrmis) as.numeric(hrmis)

# --- orgwgt, Census era Basic Monthly 1994+ --------------------------------
# Same reweight-era pattern as cmpwgt: nworwgt supersedes pworwgt for 2000-2002.
# Missing for Armed Forces members (prpertyp 3): Census gave them an earnings
# weight in 1994-1997 (none from 1998), though they have no basic weight and
# no earnings, so they entered the ORG files (Stata kept them; fixed 2026-12-09).
# Notes:
# - Sum to civilian, non-institutional population in each month
# - To obtain approximate US population with full year of data, divide orgwgt by 12
recode_orgwgt <- function(pworwgt, nworwgt, prpertyp, year, reweight_years) {
  orgwgt <- dplyr::if_else(
    year %in% reweight_years,
    as.numeric(nworwgt),
    as.numeric(pworwgt)
  )
  # only the civilian population: Armed Forces members get no weight
  orgwgt <- dplyr::if_else(prpertyp %in% 3, NA_real_, orgwgt)
  dplyr::if_else(orgwgt <= 0 | is.na(orgwgt), NA_real_, orgwgt)
}
