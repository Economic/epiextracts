# March (ASEC) recodes from the Unicon files, 1962-1997: the unicon_march
# source in variable_functions.csv, reading u_ columns (R/read/unicon.R).
# The Census years are in recode/census_march.R, in the same topic order,
# and what both eras call is in recode/march_both_eras.R. Stata runs each
# March file as March of its year with $earnerinfo = $basicfile = 0. Rows
# arrive in file order (Unicon record order), which some rules use.

# --- identifiers ------------------------------------------------------------

# month in sample: code 9 is missing in 1962 and 1967
# Notes:
# - Caution using data in 1962 and 1967.
recode_minsamp_unicon_march <- function(u_mis, year) {
  dplyr::if_else(year %in% c(1962, 1967) & u_mis == 9, NA_real_, as.numeric(u_mis))
}

#' 1969-1971 (checked over 1968-1975): a few related-subfamily heads sit
#' between two records of another household in record order but carry the
#' previous household's _hhid. Stata flags a record between two records of
#' one other household, coded as a related subfamily (famdesc 4), whose own
#' _hhid has no primary family with subfamilies (famdesc 2), and moves it to
#' the surrounding household. Returns the flag, in the rows' own order.
march_misidentified <- function(u__hhid, u_famdesc, u_recnum, year) {
  flag <- rep(FALSE, length(year))
  if (!any(year >= 1968 & year <= 1975)) {
    return(flag)
  }
  # households with a primary family with subfamilies
  own_sub <- stats::ave(as.numeric(u_famdesc %in% 2), u__hhid, FUN = max) == 1
  # in record order: between two records of another household
  o <- order(u_recnum)
  id <- u__hhid[o]
  n <- length(id)
  prev <- c(NA, id[-n])
  nxt <- c(id[-1], NA)
  between <- !is.na(prev) & !is.na(nxt) & id != prev & prev == nxt
  flag[o] <- between & u_famdesc[o] %in% 4 & !own_sub[o]
  flag & year >= 1968 & year <= 1975
}

# the household id of the previous record (record order) for flagged rows
move_to_previous <- function(x, flag, u_recnum) {
  o <- order(u_recnum)
  x_sorted <- x[o]
  prev <- c(NA, x_sorted[-length(x_sorted)])
  x_sorted[flag[o]] <- prev[flag[o]]
  x[o] <- x_sorted
  x
}

recode_hrhhid_unicon_march <- function(u_hhid, u__hhid, u_famdesc, u_recnum, year) {
  hrhhid <- dplyr::coalesce(as.character(u_hhid), "")
  move_to_previous(hrhhid, march_misidentified(u__hhid, u_famdesc, u_recnum, year), u_recnum)
}

# person line number (missing in the 1976-1978 files)
recode_pulineno_unicon_march <- function(u_lineno, year) {
  dplyr::if_else(year >= 1976 & year <= 1978, NA_real_, as.numeric(u_lineno))
}

#' Household serial number within the file: 1962 groups _hhid; 1963-1967
#' numbers households in record order (_hhid is reused for unrelated
#' households); 1968-1975 groups _hhid after moving misidentified records;
#' from 1976 the file's own sequence number.
# Notes:
# - 1963-1967 Unicon March: sequential households in record order, derived from _hhid
# - 1969-1971 Unicon March: four related subfamily heads with the previous household's _hhid are
#   moved to the household they sit in (hrhhid also corrected)
recode_hserial_unicon_march <- function(u__hhid, u_famdesc, u_recnum, u_hhseq, year) {
  yr <- unique(year)
  if (yr >= 1976) {
    return(as.numeric(u_hhseq))
  }
  if (yr >= 1963 && yr <= 1967) {
    # a new household each time _hhid changes, in record order
    o <- order(u_recnum)
    id <- u__hhid[o]
    serial <- numeric(length(id))
    serial[o] <- cumsum(c(TRUE, id[-1] != id[-length(id)]))
    return(serial)
  }
  key <- u__hhid
  if (yr >= 1968) {
    key <- move_to_previous(key, march_misidentified(u__hhid, u_famdesc, u_recnum, year), u_recnum)
  }
  # Stata's gegen group(): households numbered in sorted order of the key
  as.numeric(vctrs::vec_rank(key, ties = "dense", incomplete = "na"))
}

# --- household and family structure -----------------------------------------
recode_famid_unicon_march <- function(u_famnum, year) {
  dplyr::if_else(year >= 1963, as.numeric(u_famnum), NA_real_)
}

recode_hhtype_unicon_march <- function(u_hhtype, year) {
  dplyr::if_else(year >= 1988, as.numeric(u_hhtype), NA_real_)
}

#' Family type (1 primary family, 2 primary individual, 3 related subfamily,
#' 4 unrelated secondary family, 5 unrelated secondary individual): each
#' Unicon era codes it differently.
recode_famtype_unicon_march <- function(u_famtyp, u_famdesc, year) {
  yr <- unique(year)
  map_codes <- function(x, from) unname(c(1, 2, 3, 4, 5)[match(x, from)])
  if (yr == 1962) {
    return(map_codes(u_famtyp, c(0, 3, 1, 2, 4)))
  }
  if (yr <= 1967) {
    return(map_codes(u_famtyp, c(1, 4, 2, 3, 5)))
  }
  if (yr <= 1975) {
    return(dplyr::case_when(
      u_famdesc %in% c(1, 2) ~ 1,
      u_famdesc == 5 ~ 2,
      u_famdesc == 4 ~ 3,
      u_famdesc == 3 ~ 4,
      u_famdesc >= 6 ~ 5,
      TRUE ~ NA_real_
    ))
  }
  if (yr <= 1987) {
    return(map_codes(u_famtyp, c(0, 4, 3, 2, 1)))
  }
  as.numeric(u_famtyp)
}

# --- weights ----------------------------------------------------------------

#' ASEC person weight: Unicon wgt in hundredths (1963 and 1966 carry IPUMS
#' scaling factors); marsupwt from 1998 (in hundredths from 2019); 2014's
#' samples scaled 3/8 (redesigned) and 5/8 (traditional). Population-control
#' years use the alternate weights Census's published series use: wgtalt in
#' 1980 and 1993, the revised marsupwt_rev in 2011, 2021 and 2025.
# Notes:
# - Population controls match Census's published historical income tables
# - 1980, 1993: wgtalt (1980 and 1990 Census-based alternate weights)
# - 1962 and 1966 adjusted using IPUMS methodology
recode_asecwgt_unicon_march <- function(u_wgt, u_wgtalt, year) {
  factor <- dplyr::case_when(year == 1963 ~ 1.3675, year == 1966 ~ 0.5043, TRUE ~ 1)
  asecwgt <- dplyr::if_else(year %in% c(1980, 1993), u_wgtalt / 100, u_wgt / 100 * factor)
  dplyr::if_else(asecwgt <= 0, NA_real_, asecwgt)
}

#' Household weight. 1962-1976 (and 1980): the household head's asecwgt
#' (_relhd 1), falling back to the hhrel head in 1968-1975; 1977-1997 Unicon
#' hhwgt; from 1998 hsup_wgt (scaled as asecwgt); 1993 hhwgtalt; 2011, 2021,
#' 2025 the reference person's asecwgt. Group-quarters households are
#' missing: lvqtyp (1962: 1, 1963-1975: 2, any member), htype2 2 (1976-1987),
#' hhtype 9-10 (1988+).
# Notes:
# - Household weight, based on head of household
# - 1962-1976: Unicon March: asecwgt of household head (_relhd)
# - 1968-1975: Unicon March: falls back to asecwgt of hhrel head if no _relhd head
# - March population controls match Census's published historical income tables (see asecwgt)
# - 1980: head's asecwgt (wgtalt); 1993: hhwgtalt; 2011, 2021, 2025: reference person's revised
#   asecwgt
# - March: missing for group quarters units (lvqtyp 1962-1975, htype2 1976-1987, hhtype
#   1988-present)
recode_hhwgt_unicon_march <- function(
  asecwgt,
  hserial,
  u__relhd,
  u_hhrel,
  u_hhwgt,
  u_hhwgtalt,
  u_lvqtyp,
  u_htype2,
  hhtype,
  year
) {
  yr <- unique(year)
  head_weight <- group_max_where(asecwgt, u__relhd == 1, hserial)
  hhwgt <- if (yr <= 1976 || yr == 1980) head_weight else u_hhwgt / 100
  if (yr >= 1968 && yr <= 1975) {
    hhwgt <- dplyr::coalesce(hhwgt, group_max_where(asecwgt, u_hhrel == 1, hserial))
  }
  if (yr == 1993) {
    hhwgt <- u_hhwgtalt / 100
  }
  # group quarters
  gq <- if (yr == 1962) {
    stats::ave(as.numeric(u_lvqtyp %in% 1), hserial, FUN = max) == 1
  } else if (yr <= 1975) {
    stats::ave(as.numeric(u_lvqtyp %in% 2), hserial, FUN = max) == 1
  } else if (yr <= 1987) {
    u_htype2 %in% 2
  } else {
    hhtype %in% c(9, 10)
  }
  dplyr::if_else(gq, NA_real_, hhwgt)
}

#' Family weight. Unicon famwgt in hundredths from 1963; 1976 the asecwgt of
#' the family's first person (lowest perid); 1993 fmwgtalt; 1980 the
#' alternate weight of the member whose wgt equals Unicon famwgt (own asecwgt
#' for primary and secondary individuals, _famtyp 4 and 1); from 1998
#' fsup_wgt (scaled as asecwgt). 1963, 1964, 1966, 2011, 2021 and 2025: the
#' family reference person's asecwgt, or the first person's where a family
#' has none (file order; Stata's order after its sort can differ for ties),
#' and unrelated individuals' own.
# Notes:
# - Family weight, based on head of family
# - 1976 March: asecwgt (for first person in family)
# - 1963, 1964, 1966, 2011, 2021, 2025 March: asecwgt of family reference person (own asecwgt for
#   unrelated individuals)
# - 1980 March: wgtalt of the member whose wgt equals Unicon famwgt (own wgtalt for individuals);
#   1993 March: fmwgtalt
recode_famwgt_unicon_march <- function(
  asecwgt,
  hserial,
  famid,
  u_famwgt,
  u_fmwgtalt,
  u_wgt,
  u__famtyp,
  u_perid,
  u_famrel,
  year
) {
  yr <- unique(year)
  family <- paste(hserial, famid)
  famwgt <- if (yr == 1962) {
    rep(NA_real_, length(year))
  } else if (yr == 1976) {
    first_person <- stats::ave(u_perid, family, FUN = min)
    group_max_where(asecwgt, u_perid == first_person, family)
  } else if (yr == 1993) {
    u_fmwgtalt / 100
  } else {
    u_famwgt / 100
  }
  if (yr == 1980) {
    individual <- u__famtyp %in% c(1, 4)
    matched <- !is.na(u_wgt) & !is.na(u_famwgt) & abs(u_wgt - u_famwgt) <= 1 & !individual
    alternate <- group_max_where(asecwgt, matched, paste(family, individual))
    famwgt <- dplyr::coalesce(alternate, famwgt)
    famwgt <- dplyr::if_else(individual, asecwgt, famwgt)
  }
  if (yr %in% c(1963, 1964, 1966)) {
    famwgt <- reference_person_weight(asecwgt, family, u_famrel == 0, u_famrel == 4)
  }
  dplyr::if_else(famwgt <= 0, NA_real_, famwgt)
}

# --- recode helper ----------------------------------------------------------

# Stata's recode: listed codes replaced at once, others kept
recode_codes <- function(x, from, to) {
  x <- as.numeric(x)
  hit <- match(x, from)
  x[!is.na(hit)] <- to[hit[!is.na(hit)]]
  x
}

# --- geography --------------------------------------------------------------

# Unicon state codes to FIPS, 1963-1967; 1968-1976 code groups of small
# states (101-119 in state_geocodes.csv)
# fmt: skip
march_state_codes_1963 <- list(
  from = c(0, 1, 2, 3, 4, 5, 6, 10, 11, 13, 22, 23, 24, 25, 26, 31, 32, 33, 34, 35, 36, 37,
           41, 42, 43, 44, 45, 46, 47, 48, 49, 51, 52, 53, 54, 65, 66, 67, 68,
           71, 72, 73, 74, 75, 76, 77, 78, 85, 86, 87, 88, 89),
  to = c(NA, 23, 25, 33, 50, 44, 9, 36, 34, 42, 55, 18, 39, 17, 26, 27, 19, 29, 38, 46, 31, 20,
         10, 24, 11, 51, 54, 45, 37, 13, 12, 21, 47, 1, 28, 5, 22, 40, 48,
         30, 16, 56, 8, 35, 4, 49, 32, 2, 15, 53, 41, 6)
)
# fmt: skip
march_state_codes_1968 <- list(
  from = c(0, 11, 21, 22, 23, 31, 32, 33, 43, 51, 52, 53, 54, 55, 61, 62, 71, 72, 91, 92,
           19, 39, 41, 49, 57, 59, 69, 79, 81, 89, 99),
  to = c(NA, 9, 36, 34, 42, 39, 18, 17, 29, 11, 24, 54, 13, 12, 21, 47, 22, 48, 41, 6,
         101:111)
)
# fmt: skip
march_state_codes_1973 <- list(
  from = c(0, 14, 16, 21, 22, 23, 31, 32, 33, 53, 56, 59, 72, 92,
           19, 39, 49, 57, 58, 67, 69, 79, 89, 99),
  to = c(NA, 25, 9, 36, 34, 42, 39, 18, 17, 11, 37, 12, 48, 6,
         112, 102, 113, 114, 115, 116, 107, 117, 118, 119)
)

#' statefips (statecensus, division and region are looked up from it, as for
#' Basic). 1962: none (Stata's merge keeps only unmatched rows). 1963-1976:
#' Unicon codes recoded to FIPS, small states in groups. 1977-1997: the Census
#' state code. statefips is the geocodes' own, so codes outside it are missing.
recode_statefips_unicon_march <- function(u_state, year, state_geocodes) {
  yr <- unique(year)
  if (yr == 1962) {
    return(rep(NA_real_, length(year)))
  }
  if (yr >= 1977) {
    return(as.numeric(state_geocodes$statefips[match(u_state, state_geocodes$statecensus)]))
  }
  codes <- if (yr <= 1967) {
    march_state_codes_1963
  } else if (yr <= 1972) {
    march_state_codes_1968
  } else {
    march_state_codes_1973
  }
  statefips <- recode_codes(u_state, codes$from, codes$to)
  as.numeric(state_geocodes$statefips[match(statefips, state_geocodes$statefips)])
}

recode_countyfips_unicon_march <- function(u_cntyfp, year) {
  dplyr::if_else(year >= 1996, as.numeric(u_cntyfp), NA_real_)
}

#' metstat: citystat through 1976 (1962-1967 codes 0-1 metro, 2 not;
#' 1968-1976 codes 1-2 metro, 3 not), then metstat (1 metro, 2 not)
recode_metstat_unicon_march <- function(u_citystat, u_metstat, year) {
  yr <- unique(year)
  if (yr <= 1967) {
    return(dplyr::case_when(u_citystat == 2 ~ 0, u_citystat %in% c(0, 1) ~ 1, TRUE ~ NA_real_))
  }
  if (yr <= 1976) {
    return(dplyr::case_when(u_citystat == 3 ~ 0, u_citystat %in% c(1, 2) ~ 1, TRUE ~ NA_real_))
  }
  yes_no(u_metstat)
}

# --- demographics -------------------------------------------------------------

# Hispanic from 1971: _spneth / a_reorgn 1-7, missing for 9-10 (through
# 2002); then prdthsp, as for Basic. Missing before 1971: the files have no
# Hispanic item (it was 0 for everyone; fixed 2026-12-08). wbho and the other
# race variables are unchanged, since a missing hispanic doesn't override.
# Notes:
# - not Hispanic includes nonresponse, missing, etc., in order to be consistent with other race
#   variables like wbho
# - 1971-2002 March: "don't know" and "NA" responses (_spneth, a_reorgn 9-10) are missing; wbho
#   and other race variables still count them as not Hispanic
recode_hispanic_unicon_march <- function(u__spneth, year) {
  # no Hispanic item before 1971
  if (unique(year) < 1971) {
    return(rep(NA_real_, length(year)))
  }
  hispanic <- rep(0, length(year))
  hispanic <- stata_replace(hispanic, u__spneth >= 1 & u__spneth <= 7, 1)
  stata_replace(hispanic, u__spneth >= 9 & u__spneth <= 10, NA_real_)
}

#' wbho and wbho_only (the same in March): race 1 white, 2 black, 3 (from
#' 1989 any higher code) other; Hispanic overrides. 1962's codes run 0-2, so
#' its white (0) is missing and black and other read as white and black
#' (reproduced).
recode_wbho_unicon_march <- function(u_race, year, hispanic) {
  other <- if (unique(year) <= 1988) u_race == 3 else as_stata(u_race) >= 3
  wbho <- dplyr::case_when(u_race == 1 ~ 1, u_race == 2 ~ 2, other ~ 4, TRUE ~ NA_real_)
  stata_replace(wbho, hispanic == 1, 3)
}
# from 1988: Asian (4) apart from other (3 and, through 1995, 5)
# Notes:
# - Asians include Hawaiian/Pacific Islanders
recode_wbhao_unicon_march <- function(u_race, year, hispanic) {
  yr <- unique(year)
  if (yr < 1988) {
    return(rep(NA_real_, length(year)))
  }
  other <- if (yr <= 1995) u_race %in% c(3, 5) else u_race %in% 3
  wbhao <- dplyr::case_when(
    u_race == 1 ~ 1,
    u_race == 2 ~ 2,
    u_race == 4 ~ 4,
    other ~ 5,
    TRUE ~ NA_real_
  )
  stata_replace(wbhao, hispanic == 1, 3)
}
# race as coded: 1962 (0 white, 1 black, 2 other), 1963-1987 (3 other),
# 1988-1995 (3 American Indian, 4 Asian, 5 other), 1996-1997 (no other)
recode_raceorig_unicon_march <- function(u_race, year) {
  yr <- unique(year)
  # each era's codes and what they become; anything else is missing
  codes <- if (yr == 1962) {
    list(0:2, c(1, 2, 0))
  } else if (yr <= 1987) {
    list(1:3, c(1, 2, 0))
  } else if (yr <= 1995) {
    list(1:5, c(1:4, 0))
  } else {
    list(1:4, 1:4)
  }
  codes[[2]][match(u_race, codes[[1]])]
}
# single race: white, black, other (1988-1995: codes 4-5, so 3 is missing)
recode_wbo_only_unicon_march <- function(u_race, year) {
  yr <- unique(year)
  if (yr == 1962) {
    return(dplyr::case_when(u_race == 0 ~ 1, u_race == 1 ~ 2, u_race == 2 ~ 3, TRUE ~ NA_real_))
  }
  other <- if (yr <= 1987) {
    u_race == 3
  } else if (yr <= 1995) {
    u_race %in% 4:5
  } else {
    as_stata(u_race) >= 3
  }
  dplyr::case_when(u_race == 1 ~ 1, u_race == 2 ~ 2, other ~ 3, TRUE ~ NA_real_)
}

# citizenship from 1994: 1-4 citizens, 5 not
recode_citistat_unicon_march <- function(u_citstat, year) {
  dplyr::if_else(year >= 1994, as.numeric(u_citstat), NA_real_)
}

# Notes:
# - 1976-1982 March: Not married includes age < 14
# - 1983-1988 March: Not married includes age < 15
recode_married_unicon_march <- function(u__marstat) {
  dplyr::case_when(
    u__marstat >= 3 & u__marstat <= 6 ~ 0,
    u__marstat >= 1 & u__marstat <= 2 ~ 1,
    TRUE ~ NA_real_
  )
}

#' veteran from 1964: _vet 1-8 veterans; 1964-1967 vet 6 not, missing for
#' vet 9 (women and others out of universe, which Unicon puts in _vet 5);
#' from 1968 _vet 6 not; missing in the armed forces (_popstat 2). 1964-1967
#' vet 5 is peacetime service before June 1950 (_vet 8), a veteran (Stata set
#' it to 0 too; fixed 2026-12-08).
#' Missing in 1962 (vet all 0) and 1963: the 1963 vet holds only codes 2, 7
#' and 9 and isn't veteran status (code 2 for 22% of men 14-19, against 1% of
#' them veterans in 1964), so every man came out a veteran (fixed 2026-12-08)
recode_veteran_unicon_march <- function(u__vet, u_vet, u__popstat, year) {
  yr <- unique(year)
  veteran <- rep(NA_real_, length(year))
  # no usable veteran item before 1964
  if (yr <= 1963) {
    return(veteran)
  }
  veteran <- stata_replace(veteran, u__vet >= 1 & u__vet <= 8, 1)
  if (yr <= 1967) {
    veteran <- stata_replace(veteran, u_vet == 6, 0)
    return(stata_replace(veteran, u__popstat == 2 | u_vet == 9, NA_real_))
  }
  veteran <- stata_replace(veteran, u__vet == 6, 0)
  stata_replace(veteran, u__popstat == 2, NA_real_)
}

# --- education --------------------------------------------------------------
# highest grade attended: grdhi less one (1968-1987) or as is (1988-1991)
recode_gradehi_unicon_march <- function(u_grdhi, year) {
  yr <- unique(year)
  if (yr < 1968 || yr > 1991) {
    return(rep(NA_real_, length(year)))
  }
  dplyr::if_else(u_grdhi > 0, u_grdhi - if (yr <= 1987) 1 else 0, NA_real_)
}
# grade attained from 1992 (grdatn, then a_hga), 31-46 shifted to 1-16
recode_gradeatn_unicon_march <- function(u_grdatn, year) {
  gradeatn <- dplyr::if_else(year >= 1992, u_grdatn - 30, NA_real_)
  dplyr::if_else(gradeatn <= 0, NA_real_, gradeatn)
}

#' educ through 1991: highest grade attended (_grdhi) and whether it was
#' completed (grdcom: 1962 6 yes, 7 no; then 1 yes, 2 no). 1968-1987 first
#' set grdhi 1-12 to less than high school, then the 1968-1991 rules apply
#' (adding _grdhi 0 with grdcom other than 0). From 1992 grdatn, coded as
#' Basic's peeduca.
recode_educ_unicon_march <- function(u__grdhi, u_grdhi, u_grdcom, u_grdatn, year) {
  yr <- unique(year)
  if (yr >= 1992) {
    return(recode_educ(u_grdatn))
  }
  done <- if (yr == 1962) 6 else 1
  not_done <- if (yr == 1962) 7 else 2
  educ <- rep(NA_real_, length(year))
  if (yr <= 1967) {
    educ <- stata_replace(educ, u__grdhi >= 0 & u__grdhi <= 11, 1)
  }
  if (yr >= 1968 && yr <= 1987) {
    educ <- stata_replace(educ, u_grdhi >= 1 & u_grdhi <= 12, 1)
  }
  if (yr >= 1968) {
    educ <- stata_replace(educ, u__grdhi == 0 & u_grdcom != 0, 1)
    educ <- stata_replace(educ, u__grdhi >= 1 & u__grdhi <= 11, 1)
  }
  educ <- stata_replace(educ, u__grdhi == 12 & u_grdcom == not_done, 1)
  educ <- stata_replace(educ, u__grdhi == 12 & u_grdcom == done, 2)
  educ <- stata_replace(educ, u__grdhi == 13 & u_grdcom == not_done, 2)
  educ <- stata_replace(educ, u__grdhi == 13 & u_grdcom == done, 3)
  educ <- stata_replace(educ, u__grdhi >= 14 & u__grdhi <= 15, 3)
  educ <- stata_replace(educ, u__grdhi == 16 & u_grdcom == not_done, 3)
  educ <- stata_replace(educ, u__grdhi == 16 & u_grdcom == done, 4)
  educ <- stata_replace(educ, u__grdhi == 17 & u_grdcom == not_done, 4)
  educ <- stata_replace(educ, u__grdhi == 17 & u_grdcom == done, 5)
  stata_replace(educ, u__grdhi == 18, 5)
}

# school enrollment from 1986 (1 yes, 2 no)
recode_schenrl_unicon_march <- function(u_schenr, year) {
  dplyr::if_else(year >= 1986, yes_no(u_schenr), NA_real_)
}

# --- labor force ------------------------------------------------------------
# employment status recode: _esr through 1993 (1-2 employed, 3 unemployed,
# 7 not in the labor force; 4-6 missing), then mlr
recode_lfstat_unicon_march <- function(u__esr, u_mlr, year) {
  if (unique(year) >= 1994) {
    return(recode_lfstat(u_mlr))
  }
  dplyr::case_when(u__esr %in% c(1, 2) ~ 1, u__esr == 3 ~ 2, u__esr == 7 ~ 3, TRUE ~ NA_real_)
}

# 0 (not in universe: under 15) is missing, as in Basic; Stata kept it as 0
# (fixed 2026-11-25)
recode_dlfstat_unicon_march <- function(u_mlr, year) {
  dplyr::if_else(year >= 1994 & u_mlr > 0, as.numeric(u_mlr), NA_real_)
}

#' reason absent from work: whyabs through 1993, coded onto the 1994 codes
#' (1962 and 1963-1967 number them differently); absrsn after. 1962's raw 0
#' is "own illness" for workers with a job but not at work (_esr 2) and not
#' in universe for everyone else; Stata coded everyone 5 (fixed 2026-12-09).
recode_whyabsent_unicon_march <- function(u_whyabs, u_absrsn, u__esr, year) {
  yr <- unique(year)
  if (yr >= 1994) {
    return(dplyr::if_else(u_absrsn %in% c(-1, 0), NA_real_, as.numeric(u_absrsn)))
  }
  codes <- if (yr == 1962) {
    list(c(1, 0, 3, 2, 4), c(4, 5, 9, 10, 14))
  } else if (yr <= 1967) {
    list(c(2, 1, 4, 3, 5), c(4, 5, 9, 10, 14))
  } else {
    list(c(6, 7, 5, 2, 1, 4, 3, 8), c(1, 1, 3, 4, 5, 9, 10, 14))
  }
  whyabsent <- codes[[2]][match(u_whyabs, codes[[1]])]
  # 1962: only those absent from a job were asked
  if (yr == 1962) {
    whyabsent <- dplyr::if_else(u__esr %in% 2, whyabsent, NA_real_)
  }
  whyabsent
}

# reason unemployed from 1988: runemp (codes 1-5 onto 1, 2, 4, 5, 6), then
# runtype; pruntype from 1998 (only 0 is missing)
recode_whyunemp_unicon_march <- function(u_runemp, u_runtype, year) {
  yr <- unique(year)
  if (yr < 1988) {
    return(rep(NA_real_, length(year)))
  }
  if (yr >= 1994) {
    return(dplyr::if_else(u_runtype %in% c(-1, 0), NA_real_, as.numeric(u_runtype)))
  }
  c(1, 2, 4, 5, 6)[match(u_runemp, 1:5)]
}

# --- class of worker --------------------------------------------------------
# Unicon class codes: 1962 (0 private, 1 government, 2 self-employed),
# 1963-1987 (1 private, 2 government, 3 self-employed, 4-5 other), 1988-1997
# (1 private, 2-4 federal/state/local, 5 self-employed incorporated, 6
# unincorporated, 7-8 without pay/never worked)
# Notes:
# - 1994-present: For first job
# - Universe: Class of worker assigned (not necessarily employed)
# - Different definitions/universes: 1973-1988, 1989-1993, 1994-present
recode_selfemp_unicon_march <- function(u_class, year) {
  yr <- unique(year)
  # 1962's private class is 0, so any class counts
  if (yr == 1962) {
    return(dplyr::case_when(u_class == 2 ~ 1, u_class >= 0 ~ 0, TRUE ~ NA_real_))
  }
  class_indicator_unicon(u_class, u_class == if (yr <= 1987) 3 else 6)
}
# 1988-1997 class indicators: 0 for any class, 1 for the given code
class_1988_unicon_march <- function(u_class, year, code) {
  dplyr::if_else(year >= 1988, class_indicator_unicon(u_class, u_class == code), NA_real_)
}
# Notes:
# - 1994-present: For first job
# - Universe: Class of worker assigned (not necessarily employed)
# - Different definitions/universes: 1989-1993, 1994-present
recode_selfinc_unicon_march <- function(u_class, year) class_1988_unicon_march(u_class, year, 5)
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_pubfed_unicon_march <- function(u_class, year) class_1988_unicon_march(u_class, year, 2)
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_pubst_unicon_march <- function(u_class, year) class_1988_unicon_march(u_class, year, 3)
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_publoc_unicon_march <- function(u_class, year) class_1988_unicon_march(u_class, year, 4)
# Notes:
# - 1994-present: For first job only
recode_pubsec_unicon_march <- function(u_class, u__esr, year) {
  yr <- unique(year)
  # 1962 class: 0 private wage and salary (also not in universe outside the
  # labor force), 1 government, 2 self-employed, 3 without pay; Stata left
  # class 0 missing, dropping the private workers (fixed 2026-12-09)
  if (yr == 1962) {
    return(dplyr::case_when(
      u_class == 1 ~ 1,
      u_class %in% 2:3 ~ 0,
      u_class == 0 & u__esr %in% 1:3 ~ 0,
      TRUE ~ NA_real_
    ))
  }
  private <- if (yr <= 1967) {
    c(1, 3, 4)
  } else if (yr <= 1987) {
    c(1, 3:5)
  } else {
    c(1, 5:8)
  }
  government <- if (yr <= 1987) 2 else 2:4
  dplyr::case_when(u_class %in% government ~ 1, u_class %in% private ~ 0, TRUE ~ NA_real_)
}
# 1988-1993 class onto the Census codes; then cowjob1
recode_cow1_unicon_march <- function(u_class, u_cowjob1, year) {
  yr <- unique(year)
  if (yr < 1988) {
    return(rep(NA_real_, length(year)))
  }
  if (yr >= 1994) {
    return(dplyr::if_else(u_cowjob1 <= 0, NA_real_, as.numeric(u_cowjob1)))
  }
  c(9, 1, 2, 3, 6, 7, 8)[match(u_class, 1:7)]
}

# union membership and coverage from 1983 (1 yes, 2 no)
recode_unmem_unicon_march <- function(u_unmem, year) {
  dplyr::if_else(year >= 1983, yes_no(u_unmem), NA_real_)
}
recode_uncov_unicon_march <- function(u_uncov, year) {
  dplyr::if_else(year >= 1983, yes_no(u_uncov), NA_real_)
}

# --- unemployment and work status -------------------------------------------
# weeks looking for work from 1968 (positive values)
recode_unempdur_unicon_march <- function(u_wksun, year) {
  dplyr::if_else(year >= 1968 & u_wksun > 0, as.numeric(u_wksun), NA_real_)
}

# discouraged workers from 1994: 0 for everyone else, missing values included
recode_discwork_unicon_march <- function(u_dscwk, year) {
  dplyr::if_else(year >= 1994, dplyr::if_else(u_dscwk %in% c(1, 2), 1, 0), NA_real_)
}

#' full/part-time status from 1976: 1976-1987 _wkstat (3 and 5 onto 11 and
#' 12), 1988-1993 wkstat and wksch; not in the labor force is 1. From 1994
#' rwkstat (positive values).
# Notes:
# - 1976-1987 Unicon March: _wkstat (unemployed only), lfstat (not in labor force)
# - 1988-1993 Unicon March: wkstat, wksch (part-time for economic reasons, unemployed), lfstat
#   (not in labor force)
# - 1976-1993 March: employed full-time schedules and part-time workers (other than 1988-1993
#   economic reasons) are missing; no exact counterpart in prwkstat categories
# - Not in labor force is coded 1; IPUMS WKSTAT includes it in NIU
recode_ftptstat_unicon_march <- function(u__wkstat, u_wkstat, u_wksch, u_rwkstat, lfstat, year) {
  yr <- unique(year)
  ftptstat <- rep(NA_real_, length(year))
  if (yr < 1976) {
    return(ftptstat)
  }
  if (yr >= 1994) {
    return(dplyr::if_else(u_rwkstat > 0, as.numeric(u_rwkstat), NA_real_))
  }
  if (yr <= 1987) {
    ftptstat <- stata_replace(ftptstat, u__wkstat == 3, 11)
    ftptstat <- stata_replace(ftptstat, u__wkstat == 5, 12)
  } else {
    ftptstat <- stata_replace(ftptstat, u_wkstat == 3, 3)
    ftptstat <- stata_replace(ftptstat, u_wkstat == 5, 6)
    ftptstat <- stata_replace(ftptstat, u_wksch == 3, 11)
    ftptstat <- stata_replace(ftptstat, u_wksch == 4, 12)
  }
  stata_replace(ftptstat, lfstat == 3, 1)
}

# --- hours and earnings -----------------------------------------------------
# earnings questions from 1979
recode_paidhre_unicon_march <- function(u_ernpdh, year) {
  dplyr::if_else(year >= 1979, yes_no(u_ernpdh), NA_real_)
}

# usual weekly hours from 1979 (0 is not in universe or hours vary: missing)
# Notes:
# - 1979-1993 March: 'Hours vary' coded as 0
recode_hoursut_unicon_march <- function(u_ernush, year) {
  dplyr::if_else(year >= 1979, march_usual_hours(u_ernush, year), NA_real_)
}

# hours worked last week (1962-1967: 99 is none)
# Notes:
# - Universe/definition changes 1973-1988, 1989-1993, 1994-present
# - Top-coding inconsistent across time
# - Top-code 1973-1993: 99
# - Top-code 1994-present: 198
recode_hourslwt_unicon_march <- function(u_hours, year) {
  yr <- unique(year)
  # 1962: 100 is "not at work" (0 hours) and 99 a real value; Stata read 99
  # as not at work and left 100 missing (fixed 2026-12-09)
  if (yr == 1962) {
    return(dplyr::case_when(
      u_hours == 100 ~ 0,
      u_hours <= 99 ~ nonnegative(u_hours),
      TRUE ~ NA_real_
    ))
  }
  # 1963-1967: 99 is "not at work"
  if (yr <= 1967) {
    return(dplyr::case_when(
      u_hours == 99 ~ 0,
      u_hours < 99 ~ nonnegative(u_hours),
      TRUE ~ NA_real_
    ))
  }
  nonnegative(u_hours)
}

#' usual hours at the earnings job: ernush from 1979, a_uslhrs from 1998.
#' From 1995 only for the earnings sample (ernel == 1, prerelg from 1998),
#' row by row. Deliberate fix: Stata's `if ernel == 1 {` is a block `if`
#' that reads only the first record, which the geocode merge's unstable sort
#' picks at random, so Stata fills all rows or none, in different years from
#' build to build (DEVIATIONS.md; parity_exceptions.csv).
recode_hoursuorg_unicon_march <- function(u_ernush, u_ernel, year) {
  yr <- unique(year)
  if (yr < 1979) {
    return(rep(NA_real_, length(year)))
  }
  # 0 is not in universe (everyone outside the earnings sample before 1995)
  # or hours vary: missing (decided 2026-12-08)
  hours <- march_usual_hours(u_ernush, year)
  # 1979-1994: everyone's ernush; from 1995: the earnings sample only
  if (yr >= 1995) {
    hours[!u_ernel %in% 1] <- NA_real_
  }
  hours
}

# hours vary: the 1979-1997 item has no hours-vary code, so missing throughout
# (1994-1997 were 0 for everyone before 2026-12-08)
recode_hoursvary_unicon_march <- function(u_ernush, year) march_hours_vary(u_ernush, year)

# hourly rate from 1979
# Notes:
# - For hourly workers only; excludes overtime, tips, commissions
# - Top-code 1973-84: 99.99
# - Top-code 1985-2002, < 20 usual hours: 99.99
# - Top-code 1985-2002, 20+ usual hours: 1923.07/(usual hours)
recode_earnhour_unicon_march <- function(u_ernhr, year) {
  nonnegative(dplyr::if_else(year >= 1979, as.numeric(u_ernhr), NA_real_))
}

recode_a_earnhour_unicon_march <- function(earnhour, u_ahours, year) {
  dplyr::if_else(year >= 1976, march_allocated(earnhour, u_ahours), NA_real_)
}

# --- family -----------------------------------------------------------------

# Notes:
# - Census imputes hefaminc to remove missing — zero or near-zero missing rates reflect Census
#   imputation, not complete reporting
recode_i_faminc_unicon_march <- function(u_hfminc, year) {
  dplyr::if_else(year == 1988 | year >= 1990, march_faminc_old(u_hfminc), NA_real_)
}

# own children under 18 from 1963 (1963-1975 code 10 is missing)
# Notes:
# - Universe: family reference person or spouse
# - 1963-1967 March: topcode=7
# - 1967-present March: topcode=9
recode_ownchild_unicon_march <- function(u_child18, year) {
  yr <- unique(year)
  if (yr == 1962) {
    return(rep(NA_real_, length(year)))
  }
  dplyr::if_else(yr <= 1975 & u_child18 %in% 10, NA_real_, as.numeric(u_child18))
}

# family relationship: 1962-1967 codes 0-3 up one (4 is 0); 1968-1987 none
# Notes:
# - 1976-1987 March: famrel only breaks down sub- and secondary families, excluded
recode_famrel_unicon_march <- function(u_famrel, year) {
  yr <- unique(year)
  if (yr <= 1967) {
    return(dplyr::case_when(u_famrel == 4 ~ 0, u_famrel < 4 ~ u_famrel + 1, TRUE ~ NA_real_))
  }
  if (yr <= 1987) {
    return(rep(NA_real_, length(year)))
  }
  as.numeric(u_famrel)
}

# --- industry and occupation ------------------------------------------------
# Unicon ind: 1962 code 44 and 1963-1967 codes 45 and 99 are armed forces or
# not in universe; 0 is missing from 1968
recode_indcode_unicon_march <- function(u_ind, year) {
  yr <- unique(year)
  missing_codes <- if (yr == 1962) {
    44
  } else if (yr <= 1967) {
    c(45, 99)
  } else {
    0
  }
  dplyr::if_else(u_ind %in% missing_codes, NA_real_, as.numeric(u_ind))
}

recode_occcode_unicon_march <- function(u_occ) {
  dplyr::if_else(u_occ < 1, NA_real_, as.numeric(u_occ))
}

# --- income -----------------------------------------------------------------
# Amounts as the files carry them, from the year each first appears
march_from <- function(x, year, first) dplyr::if_else(year >= first, as.numeric(x), NA_real_)
recode_earn_unicon_march <- function(u_incern, year) march_from(u_incern, year, 1976)

# Notes:
# - Income of the person's own family; related subfamilies have their own income (see offfaminc
#   for primary and related subfamilies combined)
recode_faminc_unicon_march <- function(u__faminc, year) march_from(u__faminc, year, 1963)

recode_famern_unicon_march <- function(u_famern, year) march_from(u_famern, year, 1968)

recode_famiws_unicon_march <- function(u_fmiwag, year) march_from(u_fmiwag, year, 1976)

recode_hhinc_unicon_march <- function(u__hhinc, year) march_from(u__hhinc, year, 1968)

recode_hhpct_unicon_march <- function(u_hhpct, year) march_from(u_hhpct, year, 1976)

# wage and salary income, for ages 14+ (15+ from 1980), the income universe
# Notes:
# - Universe: age 14+ for 1962-1979, age 15+ for 1980-present
recode_wagesal_unicon_march <- function(u__incwag, age, year) {
  march_income_universe(u__incwag, age, year)
}

# --- annual work -------------------------------------------------------------
# usual weekly hours last year from 1976; 0 is missing
recode_hoursly_unicon_march <- function(u_hrslyr, year) {
  hours <- march_from(u_hrslyr, year, 1976)
  dplyr::if_else(hours == 0, NA_real_, hours)
}

# worked last year from 1989 (1 yes, 2 no)
# Notes:
# - 1988-present universe: age 15+
recode_wrkly_unicon_march <- function(u_chkwrk, year) {
  dplyr::if_else(year >= 1989, yes_no(u_chkwrk), NA_real_)
}

# weeks worked last year (1-52) from 1976, and in intervals: 1963-1975 the
# files' own intervals (codes 1-7 down one, armed forces 9 as 7), then
# grouped from the weeks; 0 weeks is missing
# Notes:
# - Zero weeks worked coded as missing
# - See i_weeksly for intervalled values back to 1963
recode_weeksly_unicon_march <- function(u_wkslyr, year) {
  march_weeks(march_from(u_wkslyr, year, 1976))
}

# Notes:
# - Binned values exist for 1962-1975 in Unicon
# - Armed forces data only available for 1963-1975 data
recode_i_weeksly_unicon_march <- function(u_wkslyr, u__esr, year) {
  yr <- unique(year)
  # 1962: the same intervals numbered from 1 (0 is zero weeks, as 1 later);
  # only February-matched records have a value (added 2026-12-09)
  if (yr == 1962) {
    return(dplyr::if_else(u_wkslyr >= 1 & u_wkslyr <= 6, as.numeric(u_wkslyr), NA_real_))
  }
  if (yr >= 1976) {
    return(march_weeks_interval(u_wkslyr))
  }
  # code 9 marks records outside the universe (no February match, Unicon
  # match 2-4), labelled Armed Forces; from 1966 only Armed Forces (_esr 0)
  # have it, but in 1963-1965 it also holds unmatched civilians, which Stata
  # coded Armed Forces (fixed 2026-12-09)
  dplyr::case_when(
    u_wkslyr >= 2 & u_wkslyr <= 7 ~ u_wkslyr - 1,
    u_wkslyr == 9 & u__esr %in% 0 ~ 7,
    TRUE ~ NA_real_
  )
}

#' class of worker on the longest job last year: 1962-1975 four classes
#' (private, government 8, self-employed 6, without pay 7; 1962 numbered from
#' 0), then the file's own codes (positive values). 1988-1989 keep it only
#' for civilians (_popstat 1) who worked last year (chkwrk 1).
# Notes:
# - 1962-1975: Self-employed, incorporated included in Private
# - 1988-1989 Unicon March: universe limited to civilians (_popstat) who worked last year per
#   interviewer check item (chkwrk)
recode_cowly_unicon_march <- function(u_clslyr, u__popstat, u_chkwrk, year) {
  yr <- unique(year)
  if (yr <= 1975) {
    from <- if (yr == 1962) 0:3 else 1:4
    return(c(1, 8, 6, 7)[match(u_clslyr, from)])
  }
  cowly <- dplyr::if_else(u_clslyr > 0, as.numeric(u_clslyr), NA_real_)
  if (yr %in% 1988:1989) {
    cowly <- dplyr::if_else(u__popstat %in% 1 & u_chkwrk %in% 1, cowly, NA_real_)
  }
  cowly
}

#' weeks looking for work last year, intervalled: codes 1-6 down one (code 7
#' and negative codes missing), from 1968; ages 14+ (15+ from 1980). From
#' 1998 welknw, 0 for anyone with no weeks looking (nwlkwk 0).
# Notes:
# - 1968-1997 Unicon March: missing for persons under 14 (1968-1979) or 15 (1980-1997); 1994
#   children miscoded as civilian adults
recode_lookdurly_unicon_march <- function(u_wklknw, age, year) {
  if (unique(year) < 1968) {
    return(rep(NA_real_, length(year)))
  }
  lookdurly <- dplyr::if_else(u_wklknw > 0 & u_wklknw < 7, u_wklknw - 1, NA_real_)
  march_income_universe(lookdurly, age, year)
}

# --- health insurance -------------------------------------------------------
# Census and Unicon code coverage items 1 yes, 2 no (0 not in universe).
# The hicovly* "any coverage" series are Stata logical expressions: 1 when
# any listed item is 1, otherwise 0 (missing items count as not covered).

#' Any coverage last year, one series per comparable span of the survey:
#' hicovly1 1988-2000 (1988-1994 also counting children's Medicaid and
#' private coverage, 2000 the as-published recodes), hicovly2 2001-2010
#' (as published; 2001-2004 with the household-wide plan flags), hicovly3
#' 2000-2014 (revised recodes; 2014 traditional questionnaire), hicovly4
#' 2014-2018 (2014 redesigned questionnaire), hicovly5 2018 on.
# Notes:
# - Covered: Medicaid, Medicare, private, or military health care (Census definition)
recode_hicovly1_unicon_march <- function(u_mcaid, u_mcare, u_covhi, u_champ, u_chmc, u_chhi, year) {
  yr <- unique(year)
  if (yr < 1988) {
    return(rep(NA_real_, length(year)))
  }
  if (yr <= 1994) {
    return(as.numeric(any_yes(u_mcaid, u_mcare, u_covhi, u_champ, u_chmc) | u_chhi %in% 1:2))
  }
  any_yes(u_mcaid, u_mcare, u_covhi, u_champ)
}

# Indian Health Service last year: 1995-2000 any "other coverage" type 4
# flag or type 7 (everyone else 0); then ihsflg
# Notes:
# - 1995-present universe: All persons (not infants born after calendar year)
recode_hiihsly_unicon_march <- function(
  u_otyp4,
  u_othstyp1,
  u_othstyp2,
  u_othstyp3,
  u_othstyp4,
  u_othstyp5,
  u_othstyp6,
  year
) {
  yr <- unique(year)
  if (yr < 1995) {
    return(rep(NA_real_, length(year)))
  }
  types <- list(u_othstyp1, u_othstyp2, u_othstyp3, u_othstyp4, u_othstyp5)
  if (yr >= 1996) {
    types <- c(types, list(u_othstyp6))
  }
  as.numeric(u_otyp4 %in% 1 | purrr::reduce(purrr::map(types, ~ .x %in% 7), `|`))
}

# Medicaid last year from 1980 (1988-1994 also children's Medicaid, chmc)
# Notes:
# - 1980-present universe: All persons (not infants born after calendar year)
recode_himcaidly_unicon_march <- function(u_mcaid, u_chmc, year) {
  yr <- unique(year)
  if (yr < 1980) {
    return(rep(NA_real_, length(year)))
  }
  himcaidly <- yes_no(u_mcaid)
  if (yr >= 1988 && yr <= 1994) {
    himcaidly <- stata_replace(himcaidly, u_mcaid == 1 | u_chmc == 1, 1)
    himcaidly <- stata_replace(himcaidly, u_mcaid == 2 & u_chmc == 2, 0)
  }
  himcaidly
}

#' Medicare last year from 1980: 1980-1987 missing outside the universe
#' (hvcare 0); 1995-1997 only where chmc is 0, 1998-2018 ch_mc 0; from 2019
#' only adults (prpertyp 2-3)
# Notes:
# - 1980-present universe: All persons (not infants born after calendar year)
recode_himcarely_unicon_march <- function(u_mcare, u_hvcare, u_chmc, year) {
  yr <- unique(year)
  if (yr < 1980) {
    return(rep(NA_real_, length(year)))
  }
  himcarely <- yes_no(u_mcare)
  if (yr <= 1987) {
    return(dplyr::if_else(u_hvcare %in% 0, NA_real_, himcarely))
  }
  if (yr >= 1995) {
    himcarely <- dplyr::if_else(u_chmc %in% 0, himcarely, NA_real_)
  }
  himcarely
}

#' Private coverage last year from 1988: covhi (1988-1994 also children's
#' private coverage, chhi 1-2), cov_hi from 1998 (1998-1999 also the
#' household-wide plan flags), priv from 2019
# Notes:
# - 1988-present universe: All persons (not infants born after calendar year)
# - 1988-1994 Unicon: adds children covered by private plans (chhi), consistent with hicovly1;
#   differs from IPUMS COVERPI
recode_hiprivly_unicon_march <- function(u_covhi, u_chhi, year) {
  yr <- unique(year)
  if (yr < 1988) {
    return(rep(NA_real_, length(year)))
  }
  hiprivly <- yes_no(u_covhi)
  if (yr <= 1994) {
    hiprivly <- stata_replace(hiprivly, u_chhi %in% 1:2, 1)
  }
  hiprivly
}

#' Other coverage last year from 1980: military/veteran (champ), plus Indian
#' Health Service from 1995; from 2019 IHS, active-duty, CHAMPVA and VA care
#' (0 only when all four are no)
# Notes:
# - 1980-present universe: All persons (not infants born after calendar year)
recode_higotherly_unicon_march <- function(u_champ, hiihsly, year) {
  yr <- unique(year)
  if (yr < 1980) {
    return(rep(NA_real_, length(year)))
  }
  if (yr <= 1994) {
    return(yes_no(u_champ))
  }
  march_other_coverage(u_champ, hiihsly)
}

recode_hiownemply_unicon_march <- function(u_hiemp, year) march_window(yes_no(u_hiemp), year, 1980)

recode_hiownpaidly_unicon_march <- function(u_hipaid, year) {
  yr <- unique(year)
  if (yr < 1980) {
    return(rep(NA_real_, length(year)))
  }
  if (yr %in% c(1980, 1995)) {
    return(yes_no(u_hipaid))
  }
  march_premium(u_hipaid)
}

# pension plan at work and inclusion in it, from 1980 (Unicon's inclusion
# item is pensincl)
# Notes:
# - 1980-present universe: Those who worked last year
recode_penplan_unicon_march <- function(u_penplan, year) march_window(yes_no(u_penplan), year, 1980)

# Notes:
# - 1980-present universe: Employer-provided pension plan
recode_penincl_unicon_march <- function(u_pensincl, year) {
  march_window(yes_no(u_pensincl), year, 1980)
}

# --- housing and family -------------------------------------------------------
recode_foodstamps_unicon_march <- function(u_fdstmp, year) {
  march_window(yes_no(u_fdstmp), year, 1980)
}

# Notes:
# - 1976-1988 universe: Households not buying and do not own their own
# - 1988-present: Households renting
recode_pubhouse_unicon_march <- function(u_public, year) march_window(yes_no(u_public), year, 1976)

# Notes:
# - 1976-present universe: Households not buying and do not own their own, but don't live in
#   public housing, pubhouse == 0
recode_rentsub_unicon_march <- function(u_rensub, year) march_window(yes_no(u_rensub), year, 1976)

# tenure from 1976 (0 is missing)
# Notes:
# - 1976-present universe: All households
recode_hhtenure_unicon_march <- function(u_tenure, year) {
  march_window(dplyr::if_else(u_tenure == 0, NA_real_, as.numeric(u_tenure)), year, 1976)
}

# Notes:
# - Universe defined for all persons that moved in the previous year
recode_dhhtype_unicon_march <- function(u_hhrel2, year) {
  march_window(march_hhtype_detail(u_hhrel2), year, 1976)
}

# kind of family from 1976: 1 husband-wife, 3 other (2019 on fkindex 1-2 kept)
# Notes:
# - Universe defined for all families
recode_famkind_unicon_march <- function(u_famunit, year) {
  march_window(dplyr::case_when(u_famunit == 1 ~ 1, u_famunit > 1 ~ 3, TRUE ~ NA_real_), year, 1976)
}

# household member with a disability from 1989
recode_disability_unicon_march <- function(u_hrcpds, year) {
  march_window(yes_no(u_hrcpds), year, 1989)
}

# parents present from 1976 (0 is missing)
# Notes:
# - Universe defined for all family members under 18
recode_parent_unicon_march <- function(u_prntrc, year) {
  march_window(dplyr::if_else(u_prntrc == 0, NA_real_, as.numeric(u_prntrc)), year, 1976)
}

# --- official poverty ---------------------------------------------------------

#' In the poverty universe: everyone but unrelated individuals under 14
#' (15 from 1980): famdesc above 4 (1963-1967) or 5 (1968-1987), then
#' famtype 5. Missing famdesc counts as above (Stata), missing age doesn't.
# Notes:
# - Universe definition from 1980-present: all persons except for unrelated individuals under age
#   15
recode_offpovuniverse_unicon_march <- function(u_famdesc, famtype, age, year) {
  yr <- unique(year)
  if (yr == 1962) {
    return(rep(NA_real_, length(year)))
  }
  youngest <- if (yr < 1980) 14 else 15
  young <- !is.na(age) & age < youngest
  unrelated <- if (yr >= 1988) famtype %in% 5 else as_stata(u_famdesc) > if (yr <= 1967) 4 else 5
  as.numeric(!(unrelated & young))
}

#' Households with a related subfamily (Stata's rsubfam, from 1968):
#' famsub 1 or more through 1987 (missing counts), famtype 3 after
march_related <- function(u_famsub, famtype, year) {
  if (unique(year) <= 1987) as_stata(u_famsub) >= 1 else famtype %in% 3
}

#' Family income for official poverty, from 1968: in households with a
#' related subfamily, the primary family's (famdesc 2 through 1987, famtype
#' 1 after) for primary-family and subfamily members (famdesc 2 or 4,
#' famtype 1 or 3); otherwise each family's own (_faminc, ftotval). Only
#' within the poverty universe.
recode_offfaminc_unicon_march <- function(
  u__faminc,
  u_famdesc,
  u_famsub,
  famtype,
  offpovuniverse,
  hrhhid,
  hserial,
  year
) {
  yr <- unique(year)
  if (yr < 1968) {
    return(rep(NA_real_, length(year)))
  }
  household <- march_household(hrhhid, hserial)
  rsubfam <- stats::ave(as.numeric(march_related(u_famsub, famtype, year)), household, FUN = max) ==
    1
  if (yr <= 1987) {
    primary <- u_famdesc %in% 2
    members <- u_famdesc %in% c(2, 4)
  } else {
    primary <- famtype %in% 1 & rsubfam
    members <- famtype %in% c(1, 3)
  }
  march_primary_family_value(u__faminc, primary, members, rsubfam, offpovuniverse, household)
}

#' Poverty threshold, from 1968: the primary family's for households with a
#' related subfamily (famtype, even before 1988), otherwise the family's own
#' (povcut, 99999 missing; fpovcut from 1998)
recode_offpovcut_unicon_march <- function(
  u_povcut,
  u_famsub,
  famtype,
  offpovuniverse,
  hrhhid,
  hserial,
  year
) {
  if (unique(year) < 1968) {
    return(rep(NA_real_, length(year)))
  }
  household <- march_household(hrhhid, hserial)
  rsubfam <- stats::ave(as.numeric(march_related(u_famsub, famtype, year)), household, FUN = max) ==
    1
  povcut <- dplyr::if_else(u_povcut == 99999, NA_real_, as.numeric(u_povcut))
  march_primary_family_value(
    povcut,
    famtype %in% 1 & rsubfam,
    famtype %in% c(1, 3),
    rsubfam,
    offpovuniverse,
    household
  )
}

#' Ratio of family income to poverty level, as coded in the files: 1968-1975
#' only below (0) or above (1) poverty (1968-1971 filled from the primary
#' family in households with a related subfamily; 1972-1975 recomputed for
#' those households as threshold < income); from 1976 the files' intervals,
#' with the lowest (1) as 0.
recode_povlev_unicon_march <- function(
  u_povlev,
  u_famsub,
  famtype,
  offfaminc,
  offpovcut,
  offpovuniverse,
  hrhhid,
  hserial,
  year
) {
  yr <- unique(year)
  if (yr < 1968) {
    return(rep(NA_real_, length(year)))
  }
  if (yr >= 1976) {
    return(dplyr::case_when(
      u_povlev == 1 ~ 0,
      u_povlev > 1 ~ as.numeric(u_povlev),
      TRUE ~ NA_real_
    ))
  }
  household <- march_household(hrhhid, hserial)
  related <- march_related(u_famsub, famtype, year)
  povlev <- dplyr::case_when(u_povlev == 1 ~ 0, u_povlev == 2 ~ 1, TRUE ~ NA_real_)
  if (yr <= 1971) {
    rsubfam <- stats::ave(as.numeric(related), household, FUN = max) == 1
    povlev <- dplyr::coalesce(povlev, group_max_where(povlev, famtype %in% 1 & rsubfam, household))
  } else {
    povlev <- dplyr::if_else(related, as.numeric(as_stata(offpovcut) < as_stata(offfaminc)), povlev)
  }
  dplyr::if_else(offpovuniverse %in% 0, NA_real_, povlev)
}
