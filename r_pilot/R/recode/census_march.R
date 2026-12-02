# March (ASEC) recodes from Census's files, 1998+: the census_march source in
# variable_functions.csv, reading m_ columns (R/read/census_march.R). The
# Unicon years are in recode/unicon_march.R, in the same topic order, and
# what both eras call is in recode/march_both_eras.R. Some recodes reuse
# Census Basic or Unicon Basic functions. Stata runs each March file as
# March of its year with $earnerinfo = $basicfile = 0.

# --- identifiers (generate_minsamp/hrhhid/hrhhid2/pulineno/hserial.do) ------

recode_minsamp_census_march <- function(m_h_mis) as.numeric(m_h_mis)

# household id: h_idnum, split into h_idnum1/h_idnum2 in 2005-2018
recode_hrhhid_census_march <- function(m_h_idnum, m_h_idnum1, year) {
  dplyr::coalesce(
    as.character(dplyr::if_else(
      year >= 2005 & year <= 2018,
      as.character(m_h_idnum1),
      as.character(m_h_idnum)
    )),
    ""
  )
}
recode_hrhhid2_census_march <- function(m_h_idnum2, year) {
  dplyr::if_else(year >= 2005 & year <= 2018, dplyr::coalesce(as.character(m_h_idnum2), ""), "")
}

recode_pulineno_census_march <- function(m_a_lineno) as.numeric(m_a_lineno)

recode_hserial_census_march <- function(m_h_seq) as.numeric(m_h_seq)

# --- household and family structure (generate_famid/personid/hhtype/famtype.do)

recode_famid_census_march <- function(m_a_famnum) as.numeric(m_a_famnum)

# person id from 2005: peridnum, a long digit string (Stata's destring; doubles both)
recode_personid_census_march <- function(m_peridnum, year) {
  dplyr::if_else(year >= 2005, suppressWarnings(as.numeric(m_peridnum)), NA_real_)
}

recode_hhtype_census_march <- function(m_hrhtype) as.numeric(m_hrhtype)

recode_famtype_census_march <- function(m_a_famtyp) as.numeric(m_a_famtyp)

# --- weights (generate_asecwgt/hhwgt/famwgt.do) ---------------------------------

# Notes:
# - Population controls match Census's published historical income tables
# - 2011: 2010 Census-based revised weights (from IPUMS ASECWT)
# - 2021: 2020 Census-based revised weights; 2025: Vintage 2025 revised weights
recode_asecwgt_census_march <- function(m_marsupwt, m_marsupwt_rev, m_redesign, year) {
  asecwgt <- dplyr::case_when(
    year == 2011 ~ as.numeric(m_marsupwt_rev),
    year %in% c(2021, 2025) ~ m_marsupwt_rev / 100,
    year == 2014 & m_redesign == 1 ~ m_marsupwt * (3 / 8),
    year == 2014 & m_redesign == 0 ~ m_marsupwt * (5 / 8),
    year >= 2019 ~ m_marsupwt / 100,
    TRUE ~ as.numeric(m_marsupwt)
  )
  dplyr::if_else(asecwgt <= 0, NA_real_, asecwgt)
}

# Notes:
# - Household weight, based on head of household
# - March population controls match Census's published historical income tables (see asecwgt)
# - 1980: head's asecwgt (wgtalt); 1993: hhwgtalt; 2011, 2021, 2025: reference person's revised
#   asecwgt
# - March: missing for group quarters units (lvqtyp 1962-1975, htype2 1976-1987, hhtype
#   1988-present)
recode_hhwgt_census_march <- function(
  asecwgt,
  hserial,
  m_hsup_wgt,
  m_redesign,
  m_a_exprrp,
  hhtype,
  year
) {
  yr <- unique(year)
  hhwgt <- if (yr <= 2013) {
    dplyr::if_else(m_hsup_wgt > 0, as.numeric(m_hsup_wgt), NA_real_)
  } else if (yr == 2014) {
    dplyr::case_when(
      m_redesign == 1 ~ m_hsup_wgt * (3 / 8),
      m_redesign == 0 ~ m_hsup_wgt * (5 / 8),
      TRUE ~ NA_real_
    )
  } else if (yr <= 2018) {
    as.numeric(m_hsup_wgt)
  } else {
    m_hsup_wgt / 100
  }
  if (yr %in% c(2011, 2021, 2025)) {
    hhwgt <- group_max_where(asecwgt, m_a_exprrp %in% c(1, 2), hserial)
  }
  dplyr::if_else(hhtype %in% c(9, 10), NA_real_, hhwgt)
}

# Notes:
# - Family weight, based on head of family
# - 1963, 1964, 1966, 2011, 2021, 2025 March: asecwgt of family reference person (own asecwgt for
#   unrelated individuals)
recode_famwgt_census_march <- function(
  asecwgt,
  hserial,
  famid,
  m_fsup_wgt,
  m_redesign,
  m_a_famrel,
  year
) {
  yr <- unique(year)
  famwgt <- if (yr == 2014) {
    dplyr::case_when(
      m_redesign == 1 ~ m_fsup_wgt * (3 / 8),
      m_redesign == 0 ~ m_fsup_wgt * (5 / 8),
      TRUE ~ NA_real_
    )
  } else if (yr >= 2019) {
    m_fsup_wgt / 100
  } else {
    as.numeric(m_fsup_wgt)
  }
  if (yr %in% c(2011, 2021, 2025)) {
    famwgt <- reference_person_weight(
      asecwgt,
      paste(hserial, famid),
      m_a_famrel == 1,
      m_a_famrel == 0
    )
  }
  dplyr::if_else(famwgt <= 0, NA_real_, famwgt)
}

# --- geography (generate_statefips/countyfips/metstat.do) ---------------------

# 1998-2000 the Census state code (hg_st60, which keeps its own value labels:
# see value_label_overrides), then gestfips
recode_statefips_census_march <- function(m_hg_st60, m_gestfips, year, state_geocodes) {
  statefips <- if (unique(year) <= 2000) {
    state_geocodes$statefips[match(m_hg_st60, state_geocodes$statecensus)]
  } else {
    state_geocodes$statefips[match(m_gestfips, state_geocodes$statefips)]
  }
  as.numeric(statefips)
}

recode_countyfips_census_march <- function(m_geco, m_gtco, year) {
  dplyr::if_else(year <= 2004, as.numeric(m_geco), as.numeric(m_gtco))
}
# cbsafips/cbsasize from 2004m5, so March 2005 on
recode_cbsafips_census_march <- function(m_gtcbsa, year) {
  dplyr::if_else(year >= 2005, as.numeric(m_gtcbsa), NA_real_)
}
recode_cbsasize_census_march <- function(m_gtcbsasz, year) {
  dplyr::if_else(year >= 2005, as.numeric(m_gtcbsasz), NA_real_)
}

recode_metstat_census_march <- function(m_hmsa_r, m_gtmetsta, year) {
  yes_no(if (unique(year) <= 2004) m_hmsa_r else m_gtmetsta)
}

# --- demographics (generate_age/female/hispanic/wb*.do, citistat, citizen,
# married, veteran) --------------------------------------------------------
recode_raw_age_census_march <- function(m_a_age) as.numeric(m_a_age)
recode_female_census_march <- function(m_a_sex) recode_female_unicon(m_a_sex)

# Notes:
# - not Hispanic includes nonresponse, missing, etc., in order to be consistent with other race
#   variables like wbho
# - 1971-2002 March: "don't know" and "NA" responses (_spneth, a_reorgn 9-10) are missing; wbho
#   and other race variables still count them as not Hispanic
recode_hispanic_census_march <- function(m_a_reorgn, m_prdthsp, year) {
  if (unique(year) >= 2003) {
    return(recode_hispanic(year, NA_real_, m_prdthsp))
  }
  recode_hispanic_unicon_march(m_a_reorgn, year)
}

# 1998-2002 a_race (1 white, 2 black, 3 American Indian, 4 Asian), coded as
# Basic's perace; from 2003 prdtrace, as Basic's ptdtrace (the detailed
# codes change in 2013 for March)
# Notes:
# - From 2003, black includes all respondents listing black; other includes all respondents
#   listing non-white or non-black races, except those also listing black
recode_wbho_census_march <- function(m_a_race, m_prdtrace, year, month, hispanic) {
  if (unique(year) >= 2003) {
    return(recode_wbho(year, month, NA_real_, m_prdtrace, hispanic))
  }
  recode_wbho_unicon_march(m_a_race, year, hispanic)
}
# Notes:
# - Asians include Hawaiian/Pacific Islanders
# - From 2003, black includes all respondents listing black; other includes all respondents
#   listing non-white or non-black races, except those also listing black
recode_wbhao_census_march <- function(m_a_race, m_prdtrace, year, month, hispanic) {
  recode_wbhao(year, month, m_a_race, m_prdtrace, hispanic)
}
# multiple races from 2003, except 2012 (its window ends at 2012m1)
# Notes:
# - From 2003, black, white, and other exclude all respondents listing more than one race, except
#   AI-Asian, AI-HP, Asian-HP, which are included in other
recode_wbhom_census_march <- function(m_prdtrace, year, month, hispanic) {
  dplyr::if_else(year == 2012, NA_real_, recode_wbhom(year, month, m_prdtrace, hispanic))
}
# Notes:
# - Asians include Hawaiian/Pacific Islanders
recode_wbhaom_census_march <- function(m_prdtrace, year, month, hispanic) {
  dplyr::if_else(year == 2012, NA_real_, recode_wbhaom(year, month, m_prdtrace, hispanic))
}
recode_raceorig_census_march <- function(m_a_race, m_prdtrace, year, month) {
  recode_raceorig(year, month, m_a_race, m_prdtrace)
}
recode_wbo_only_census_march <- function(m_a_race, m_prdtrace, year) {
  race <- if (unique(year) <= 2002) m_a_race else m_prdtrace
  dplyr::case_when(race == 1 ~ 1, race == 2 ~ 2, as_stata(race) >= 3 ~ 3, TRUE ~ NA_real_)
}
recode_wbho_only_census_march <- function(m_a_race, m_prdtrace, year, hispanic) {
  wbho <- c(1, 2, 4)[recode_wbo_only_census_march(m_a_race, m_prdtrace, year)]
  stata_replace(wbho, hispanic == 1, 3)
}

recode_citistat_census_march <- function(m_prcitshp) as.numeric(m_prcitshp)

recode_married_census_march <- function(m_a_maritl) {
  dplyr::case_when(
    m_a_maritl >= 4 & m_a_maritl <= 7 ~ 0,
    m_a_maritl >= 1 & m_a_maritl <= 3 ~ 1,
    TRUE ~ NA_real_
  )
}

# a_vet through 2005, then peafever/peafwhn1
# Notes:
# - Significant question change in 2005m8
# - 2011 March: differs from IPUMS VETSTAT for 403 16-17 year olds at the age-17 universe
#   boundary (edited cases, pxafever); EPI follows the Census file
recode_veteran_census_march <- function(m_a_vet, m_peafever, m_peafwhn1, year) {
  veteran <- rep(NA_real_, length(year))
  if (unique(year) <= 2005) {
    veteran <- stata_replace(veteran, m_a_vet == 6, 0)
    return(stata_replace(veteran, m_a_vet >= 1 & m_a_vet <= 5, 1))
  }
  veteran <- stata_replace(veteran, m_peafever == 2, 0)
  stata_replace(veteran, m_peafwhn1 >= 1 & m_peafwhn1 <= 9, 1)
}

# --- education (generate_gradehi/gradeatn/educ.do) -----------------------------
# highest grade attended: grdhi less one (1968-1987) or as is (1988-1991)

recode_gradeatn_census_march <- function(m_a_hga) {
  gradeatn <- m_a_hga - 30
  dplyr::if_else(gradeatn <= 0, NA_real_, gradeatn)
}

recode_educ_census_march <- function(m_a_hga) recode_educ(m_a_hga)

recode_schenrl_census_march <- function(m_a_enrlw) yes_no(m_a_enrlw)

# --- labor force (generate_lfstat/dlfstat/whyabsent/whyunemp.do, ...) ---------
# employment status recode: _esr through 1993 (1-2 employed, 3 unemployed,
# 7 not in the labor force; 4-6 missing), then mlr

recode_lfstat_census_march <- function(m_pemlr) recode_lfstat(m_pemlr)

recode_dlfstat_census_march <- function(m_pemlr) {
  dplyr::if_else(m_pemlr <= 0, NA_real_, as.numeric(m_pemlr))
}

recode_whyabsent_census_march <- function(m_peabsrsn) {
  dplyr::if_else(m_peabsrsn %in% c(-1, 0), NA_real_, as.numeric(m_peabsrsn))
}

recode_whyunemp_census_march <- function(m_pruntype) {
  dplyr::if_else(m_pruntype %in% 0, NA_real_, as.numeric(m_pruntype))
}

# --- class of worker (generate_selfemp/selfinc/cow1/pub*.do) -------------------
# Unicon class codes: 1962 (0 private, 1 government, 2 self-employed),
# 1963-1987 (1 private, 2 government, 3 self-employed, 4-5 other), 1988-1997
# (1 private, 2-4 federal/state/local, 5 self-employed incorporated, 6
# unincorporated, 7-8 without pay/never worked)

# Census class codes (peio1cow): the Basic recodes
# Notes:
# - 1994-present: For first job
# - Universe: Class of worker assigned (not necessarily employed)
# - Different definitions/universes: 1973-1988, 1989-1993, 1994-present
recode_selfemp_census_march <- function(m_peio1cow) recode_selfemp(m_peio1cow)
# Notes:
# - 1994-present: For first job
# - Universe: Class of worker assigned (not necessarily employed)
# - Different definitions/universes: 1989-1993, 1994-present
recode_selfinc_census_march <- function(m_peio1cow) recode_selfinc(m_peio1cow)
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_pubfed_census_march <- function(m_peio1cow) recode_pubfed(m_peio1cow)
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_pubst_census_march <- function(m_peio1cow) recode_pubst(m_peio1cow)
# Notes:
# - Different definitions/universes in 1989-1993, 1994-present
# - 1994-present: For first job only
recode_publoc_census_march <- function(m_peio1cow) recode_publoc(m_peio1cow)
# Notes:
# - 1994-present: For first job only
recode_pubsec_census_march <- function(m_peio1cow) recode_pubsec(m_peio1cow)
recode_cow1_census_march <- function(m_peio1cow) recode_cow1(m_peio1cow)

recode_unmem_census_march <- function(m_a_unmem) yes_no(m_a_unmem)
recode_uncov_census_march <- function(m_a_uncov) yes_no(m_a_uncov)

# --- unemployment and work status (generate_unempdur/discwork/ftptstat.do) ------
# weeks looking for work from 1968 (positive values)

recode_unempdur_census_march <- function(m_a_wkslk) {
  dplyr::if_else(m_a_wkslk > 0, as.numeric(m_a_wkslk), NA_real_)
}

recode_discwork_census_march <- function(m_prdisc) recode_discwork(m_prdisc)

# Notes:
# - Not in labor force is coded 1; IPUMS WKSTAT includes it in NIU
recode_ftptstat_census_march <- function(m_prwkstat) recode_ftptstat(m_prwkstat)

# --- hours and earnings (generate_paidhre/hours*/earnhour/a_earnhour.do) ---------
# earnings questions from 1979

recode_paidhre_census_march <- function(m_a_hrlywk) yes_no(m_a_hrlywk)

recode_hoursut_census_march <- function(m_a_uslhrs) nonnegative(m_a_uslhrs)

# Notes:
# - Universe/definition changes 1973-1988, 1989-1993, 1994-present
# - Top-coding inconsistent across time
# - Top-code 1994-present: 198
recode_hourslwt_census_march <- function(m_a_hrs1) nonnegative(m_a_hrs1)

recode_hoursuorg_census_march <- function(m_a_uslhrs, m_prerelg) {
  # the earnings sample only (prerelg == 1), row by row
  dplyr::if_else(m_prerelg %in% 1, nonnegative(m_a_uslhrs), NA_real_)
}

recode_hoursvary_census_march <- function(m_a_uslhrs) march_hours_vary(m_a_uslhrs)

# Notes:
# - For hourly workers only; excludes overtime, tips, commissions
# - Top-code 1985-2002, < 20 usual hours: 99.99
# - Top-code 1985-2002, 20+ usual hours: 1923.07/(usual hours)
# - Top-code 2003-present, < 29 usual hours: 99.99
# - Top-code 2003-present, 29+ usual hours: 2885.07/(usual hours)
recode_earnhour_census_march <- function(m_a_hrspay) nonnegative(m_a_hrspay)

recode_a_earnhour_census_march <- function(earnhour, m_aphrs, m_a1hrs, m_axhrs, year) {
  yr <- unique(year)
  flag <- if (yr <= 2006) {
    m_aphrs
  } else if (yr <= 2010) {
    m_a1hrs
  } else {
    m_axhrs
  }
  march_allocated(earnhour, flag)
}

# --- family (generate_i_faminc/ownchild/famrel.do) -----------------------------

# Notes:
# - Census imputes hefaminc to remove missing — zero or near-zero missing rates reflect Census
#   imputation, not complete reporting
recode_i_faminc_census_march <- function(m_h_faminc, m_hufaminc, m_hefaminc, m_ftot_r, year) {
  yr <- unique(year)
  if (yr <= 2004) {
    return(march_faminc_old(m_h_faminc))
  }
  if (yr <= 2018) {
    x <- if (yr <= 2009) m_hufaminc else m_hefaminc
    return(dplyr::case_when(
      x < 0 ~ NA_real_,
      x <= 11 ~ as.numeric(x),
      x >= 12 & x <= 13 ~ 12,
      x >= 14 ~ x - 1,
      TRUE ~ NA_real_
    ))
  }
  # ftot_r's $5,000 brackets (2,500 at the bottom) grouped
  dplyr::case_when(
    m_ftot_r <= 2 ~ 1,
    m_ftot_r <= 6 ~ m_ftot_r - 1,
    m_ftot_r <= 8 ~ 6,
    m_ftot_r <= 10 ~ 7,
    m_ftot_r <= 12 ~ 8,
    m_ftot_r <= 14 ~ 9,
    m_ftot_r <= 16 ~ 10,
    m_ftot_r <= 20 ~ 11,
    m_ftot_r <= 30 ~ 12,
    m_ftot_r <= 40 ~ 13,
    m_ftot_r == 41 ~ 14,
    TRUE ~ NA_real_
  )
}

# Notes:
# - Universe: family reference person or spouse
# - 1967-present March: topcode=9
recode_ownchild_census_march <- function(m_fownu18) as.numeric(m_fownu18)

recode_famrel_census_march <- function(m_a_famrel) nonnegative(m_a_famrel)

# --- industry and occupation (generate_indcode/occcode/mind16/...03.do) --------
# Unicon ind: 1962 code 44 and 1963-1967 codes 45 and 99 are armed forces or
# not in universe; 0 is missing from 1968

# a_ind through 2002, then peioind; 0 is missing
recode_indcode_census_march <- function(m_a_ind, m_peioind, year) {
  indcode <- if (unique(year) <= 2002) m_a_ind else m_peioind
  dplyr::if_else(indcode == 0, NA_real_, as.numeric(indcode))
}

recode_occcode_census_march <- function(m_a_occ, m_peioocc, year) {
  occcode <- if (unique(year) <= 2002) m_a_occ else m_peioocc
  dplyr::if_else(occcode < 1, NA_real_, as.numeric(occcode))
}

# Census detailed/major industry and occupation recodes from 2003; each
# script sets a different floor to missing (dind03/docc03 0 or less,
# mind03 below 1); mocc03's script kept 0 (not in universe), which is missing
# here, as in Basic (fixed 2026-11-25)
# Notes:
# - Detailed industry recode by Census, consistent for 2003-present
recode_dind03_census_march <- function(m_a_dtind, year) march_recode_2003(m_a_dtind, year, 1)
# Notes:
# - Major industry recode by Census, consistent for 2003-present
recode_mind03_census_march <- function(m_a_mjind, year) march_recode_2003(m_a_mjind, year, 1)
# Notes:
# - Detailed occupation recode by Census, consistent for 2003-present
recode_docc03_census_march <- function(m_a_dtocc, year) march_recode_2003(m_a_dtocc, year, 1)
# Notes:
# - Major occupation recode by Census, consistent for 2003-present
recode_mocc03_census_march <- function(m_a_mjocc, year) march_recode_2003(m_a_mjocc, year, 1)
march_recode_2003 <- function(x, year, lowest) {
  dplyr::if_else(year >= 2003 & x >= lowest, as.numeric(x), NA_real_)
}

# --- income (generate_earn/wagesal/faminc/famern/famiws/hhinc/hhpct.do) --------
# Amounts as the files carry them, from the year each first appears

recode_earn_census_march <- function(m_pearnval) as.numeric(m_pearnval)

# Notes:
# - Income of the person's own family; related subfamilies have their own income (see offfaminc
#   for primary and related subfamilies combined)
recode_faminc_census_march <- function(m_ftotval) as.numeric(m_ftotval)

recode_famern_census_march <- function(m_fearnval) as.numeric(m_fearnval)

recode_famiws_census_march <- function(m_fwsval) as.numeric(m_fwsval)

recode_hhinc_census_march <- function(m_htotval) as.numeric(m_htotval)

recode_hhpct_census_march <- function(m_hpctcut) as.numeric(m_hpctcut)

# Notes:
# - Universe: age 14+ for 1962-1979, age 15+ for 1980-present
recode_wagesal_census_march <- function(m_wsal_val, age, year) {
  march_income_universe(m_wsal_val, age, year)
}

# --- annual work (generate_hoursly/wrkly/weeksly/i_weeksly/cowly/lookdurly.do)
# usual weekly hours last year from 1976; 0 is missing

recode_hoursly_census_march <- function(m_hrswk) {
  dplyr::if_else(m_hrswk == 0, NA_real_, as.numeric(m_hrswk))
}

# Notes:
# - 1988-present universe: age 15+
recode_wrkly_census_march <- function(m_wrk_ck) yes_no(m_wrk_ck)

# Notes:
# - Zero weeks worked coded as missing
recode_weeksly_census_march <- function(m_wkswork) march_weeks(m_wkswork)

recode_i_weeksly_census_march <- function(m_wkswork) march_weeks_interval(m_wkswork)

recode_cowly_census_march <- function(m_ljcw) {
  dplyr::if_else(m_ljcw > 0, as.numeric(m_ljcw), NA_real_)
}

# Notes:
# - 1998-present CPS March: not looking if detailed weeks looking (nwlkwk) is 0 (one record each
#   in 2011, 2013, 2014)
recode_lookdurly_census_march <- function(m_welknw, m_nwlkwk) {
  lookdurly <- dplyr::if_else(m_welknw > 0 & m_welknw < 7, m_welknw - 1, NA_real_)
  stata_replace(lookdurly, m_nwlkwk == 0 & lookdurly > 0, 0)
}

# --- health insurance (generate_hicov*/hi*ly/hiown*.do) -------------------------
# Census and Unicon code coverage items 1 yes, 2 no (0 not in universe).
# The hicovly* "any coverage" series are Stata logical expressions: 1 when
# any listed item is 1, otherwise 0 (missing items count as not covered).

# current coverage from 2014 (now_anycov through 2018, then now_cov)
# Notes:
# - 2014-present universe: All persons (not infants born after calendar year)
recode_hicov_census_march <- function(m_now_anycov, m_now_cov, year) {
  march_window(yes_no(if (unique(year) <= 2018) m_now_anycov else m_now_cov), year, 2014)
}

# Notes:
# - Covered: Medicaid, Medicare, private, or military health care (Census definition)
recode_hicovly1_census_march <- function(
  m_mcaid,
  m_mcare,
  m_cov_hi,
  m_champ,
  m_mcaid_orig,
  m_mcare_orig,
  m_cov_hi_orig,
  m_champ_orig,
  year
) {
  yr <- unique(year)
  if (yr <= 1999) {
    return(any_yes(m_mcaid, m_mcare, m_cov_hi, m_champ))
  }
  march_window(any_yes(m_mcaid_orig, m_mcare_orig, m_cov_hi_orig, m_champ_orig), year, 2000, 2000)
}
# Notes:
# - Census HIA series (March 2007 revision); calendar year 1999 not reproducible from public file
# - Covered: Medicaid, Medicare, private, or military health care (Census definition)
recode_hicovly2_census_march <- function(
  m_mcaid_orig,
  m_mcare_orig,
  m_cov_hi_orig,
  m_champ_orig,
  m_allempl,
  m_allpriv,
  year
) {
  yr <- unique(year)
  covered <- if (yr <= 2004) {
    any_yes(m_mcaid_orig, m_mcare_orig, m_cov_hi_orig, m_champ_orig, m_allempl, m_allpriv)
  } else {
    any_yes(m_mcaid_orig, m_mcare_orig, m_cov_hi_orig, m_champ_orig)
  }
  march_window(covered, year, 2001, 2010)
}
# Notes:
# - Census HIB series (September 2011 revision); includes verification question
# - Covered: Medicaid, Medicare, private, or military health care (Census definition)
# - 2000 uses 1990-based weights; Census HIB 1999 uses 2000-based weights
# - 2014: traditional-questionnaire records only; for population counts divide the weights by 5/8
recode_hicovly3_census_march <- function(m_mcaid, m_mcare, m_cov_hi, m_champ, m_redesign, year) {
  covered <- march_window(any_yes(m_mcaid, m_mcare, m_cov_hi, m_champ), year, 2000, 2014)
  dplyr::if_else(year == 2014 & !m_redesign %in% 0, NA_real_, covered)
}
# Notes:
# - Covered: Medicaid, Medicare, private, or military health care (Census definition)
# - 2014: redesigned-questionnaire records only; for population counts divide the weights by 3/8
recode_hicovly4_census_march <- function(m_mcaid, m_mcare, m_cov_hi, m_champ, m_redesign, year) {
  covered <- march_window(any_yes(m_mcaid, m_mcare, m_cov_hi, m_champ), year, 2014, 2018)
  dplyr::if_else(year == 2014 & !m_redesign %in% 1, NA_real_, covered)
}
# Notes:
# - 2018: 2018 CPS ASEC Bridge File coverage merged onto production records; production weights
recode_hicovly5_census_march <- function(m_cov_bridge, m_cov, year) {
  march_window(yes_no(if (unique(year) == 2018) m_cov_bridge else m_cov), year, 2018)
}

# Notes:
# - 1995-present universe: All persons (not infants born after calendar year)
recode_hiihsly_census_march <- function(
  m_otyp_4,
  m_othstyp1,
  m_othstyp2,
  m_othstyp3,
  m_othstyp4,
  m_othstyp5,
  m_othstyp6,
  m_ihsflg,
  year
) {
  if (unique(year) >= 2001) {
    return(yes_no(m_ihsflg))
  }
  types <- list(m_othstyp1, m_othstyp2, m_othstyp3, m_othstyp4, m_othstyp5, m_othstyp6)
  as.numeric(m_otyp_4 %in% 1 | purrr::reduce(purrr::map(types, ~ .x %in% 7), `|`))
}

# Notes:
# - 1980-present universe: All persons (not infants born after calendar year)
recode_himcaidly_census_march <- function(m_mcaid) yes_no(m_mcaid)

# Notes:
# - 1980-present universe: All persons (not infants born after calendar year)
recode_himcarely_census_march <- function(m_mcare, m_ch_mc, m_prpertyp, year) {
  in_universe <- if (unique(year) <= 2018) m_ch_mc %in% 0 else m_prpertyp %in% 2:3
  dplyr::if_else(in_universe, yes_no(m_mcare), NA_real_)
}

# Notes:
# - 1988-present universe: All persons (not infants born after calendar year)
# - 1998-1999 CPS: adds allempl, allpriv from Census June 2007 health insurance revision
# - 2000-2010 CPS: recodes from Census September 2011 health insurance revision
recode_hiprivly_census_march <- function(m_cov_hi, m_allempl, m_allpriv, m_priv, year) {
  yr <- unique(year)
  if (yr >= 2019) {
    return(yes_no(m_priv))
  }
  hiprivly <- yes_no(m_cov_hi)
  if (yr <= 1999) {
    hiprivly <- stata_replace(hiprivly, m_allempl %in% 1 | m_allpriv %in% 1, 1)
  }
  hiprivly
}

# Notes:
# - 1980-present universe: All persons (not infants born after calendar year)
recode_higotherly_census_march <- function(
  m_champ,
  hiihsly,
  m_ihsflg,
  m_mil,
  m_champva,
  m_vacare,
  year
) {
  if (unique(year) <= 2018) {
    return(march_other_coverage(m_champ, hiihsly))
  }
  higotherly <- rep(NA_real_, length(year))
  higotherly <- stata_replace(
    higotherly,
    m_ihsflg == 1 | m_mil == 1 | m_champva == 1 | m_vacare == 1,
    1
  )
  stata_replace(higotherly, m_ihsflg == 2 & m_mil == 2 & m_champva == 2 & m_vacare == 2, 0)
}

# own employer group plan: current from 2019 (now_owngrp); last year from
# 1980 (hiemp), owngrp from 2019
# Notes:
# - Universe: all persons with employment-based coverage
recode_hiownemp_census_march <- function(m_now_owngrp, year) {
  march_window(yes_no(m_now_owngrp), year, 2019)
}

# Notes:
# - Universe 1998-2018: those who worked last year
# - Universe 2019-present: all persons with employment-based coverage
recode_hiownemply_census_march <- function(m_hiemp, m_owngrp, year) {
  yes_no(if (unique(year) <= 2018) m_hiemp else m_owngrp)
}

# paid some or all of the premium (1-2) or none (3); 1980 and 1995 code it
# 1 paid, 2 not
# Notes:
# - Universe: policyholders of employer/union-provided health insurance in their own name
#   (hiownemp == 1)
recode_hiownpaid_census_march <- function(m_now_hipaid, year) {
  march_window(march_premium(m_now_hipaid), year, 2019)
}

recode_hiownpaidly_census_march <- function(m_hipaid) march_premium(m_hipaid)

# Notes:
# - 1980-present universe: Those who worked last year
recode_penplan_census_march <- function(m_penplan) yes_no(m_penplan)

# Notes:
# - 1980-present universe: Employer-provided pension plan
recode_penincl_census_march <- function(m_penincl) yes_no(m_penincl)

# --- housing and family (generate_foodstamps/pubhouse/hhtenure/rentsub/
# dhhtype/famkind/disability/parent/redesign.do) ---------------------------------

recode_foodstamps_census_march <- function(m_hfoodsp) yes_no(m_hfoodsp)

# Notes:
# - 1988-present: Households renting
recode_pubhouse_census_march <- function(m_hpublic) yes_no(m_hpublic)

# Notes:
# - 1976-present universe: Households not buying and do not own their own, but don't live in
#   public housing, pubhouse == 0
recode_rentsub_census_march <- function(m_hlorent) yes_no(m_hlorent)

# Notes:
# - 1976-present universe: All households
recode_hhtenure_census_march <- function(m_h_tenure) {
  dplyr::if_else(m_h_tenure == 0, NA_real_, as.numeric(m_h_tenure))
}

# Notes:
# - Universe defined for all persons that moved in the previous year
recode_dhhtype_census_march <- function(m_hhdrel) march_hhtype_detail(m_hhdrel)

# Notes:
# - Universe defined for all families
recode_famkind_census_march <- function(m_fkind, m_fkindex, year) {
  if (unique(year) <= 2018) {
    return(dplyr::case_when(m_fkind == 1 ~ 1, m_fkind > 1 ~ 3, TRUE ~ NA_real_))
  }
  dplyr::case_when(m_fkindex < 3 ~ as.numeric(m_fkindex), m_fkindex >= 3 ~ 3, TRUE ~ NA_real_)
}

recode_disability_census_march <- function(m_hdis_yn) yes_no(m_hdis_yn)

# Notes:
# - Universe defined for all family members under 18
recode_parent_census_march <- function(m_parent) {
  dplyr::if_else(m_parent == 0, NA_real_, as.numeric(m_parent))
}

# 2014's redesigned (1) and traditional (0) questionnaire samples
recode_redesign_census_march <- function(m_redesign, year) {
  dplyr::if_else(year == 2014 & m_redesign %in% 0:1, as.numeric(m_redesign), NA_real_)
}

# --- official poverty (generate_offpovuniverse/offfaminc/offpovcut/offpov/
# povlev/povrate.do) ----------------------------------------------------------------

# Notes:
# - Universe definition from 1980-present: all persons except for unrelated individuals under age
#   15
recode_offpovuniverse_census_march <- function(famtype, age) {
  as.numeric(!(famtype %in% 5 & !is.na(age) & age < 15))
}

recode_offfaminc_census_march <- function(
  m_ftotval,
  famtype,
  offpovuniverse,
  hrhhid,
  hserial,
  year
) {
  household <- march_household(hrhhid, hserial)
  rsubfam <- stats::ave(as.numeric(famtype %in% 3), household, FUN = max) == 1
  march_primary_family_value(
    m_ftotval,
    famtype %in% 1 & rsubfam,
    famtype %in% c(1, 3),
    rsubfam,
    offpovuniverse,
    household
  )
}

recode_offpovcut_census_march <- function(m_fpovcut, famtype, offpovuniverse, hrhhid, hserial) {
  household <- march_household(hrhhid, hserial)
  rsubfam <- stats::ave(as.numeric(famtype %in% 3), household, FUN = max) == 1
  march_primary_family_value(
    m_fpovcut,
    famtype %in% 1 & rsubfam,
    famtype %in% c(1, 3),
    rsubfam,
    offpovuniverse,
    household
  )
}

recode_povlev_census_march <- function(m_famlis) {
  dplyr::case_when(m_famlis == 1 ~ 0, m_famlis > 1 ~ as.numeric(m_famlis), TRUE ~ NA_real_)
}

# --- Supplemental Poverty Measure, from 2010 -------------------------------------
# the SPM unit's items: spmu_ names through 2018, spm_ from 2019
march_spm <- function(old, new, year) {
  yr <- unique(year)
  if (yr < 2010) {
    return(rep(NA_real_, length(year)))
  }
  as.numeric(if (yr <= 2018) old else new)
}
recode_spmpov_census_march <- function(m_spmu_poor, m_spm_poor, year) {
  march_spm(m_spmu_poor, m_spm_poor, year)
}
recode_spmpovcut_census_march <- function(m_spmu_povthreshold, m_spm_povthreshold, year) {
  march_spm(m_spmu_povthreshold, m_spm_povthreshold, year)
}
recode_spmresources_census_march <- function(m_spmu_resources, m_spm_resources, year) {
  march_spm(m_spmu_resources, m_spm_resources, year)
}
recode_spmeitc_census_march <- function(m_spmu_eitc, m_spm_eitc, year) {
  march_spm(m_spmu_eitc, m_spm_eitc, year)
}
recode_spmfedtax_census_march <- function(m_spmu_fedtax, m_spm_fedtax, year) {
  march_spm(m_spmu_fedtax, m_spm_fedtax, year)
}
recode_spmstatetax_census_march <- function(m_spmu_sttax, m_spm_sttax, year) {
  march_spm(m_spmu_sttax, m_spm_sttax, year)
}
recode_spmschlunch_census_march <- function(m_spmu_schlunch, m_spm_schlunch, year) {
  march_spm(m_spmu_schlunch, m_spm_schlunch, year)
}
recode_spmsnap_census_march <- function(m_spmu_snapsub, m_spm_snapsub, year) {
  march_spm(m_spmu_snapsub, m_spm_snapsub, year)
}
recode_spmwic_census_march <- function(m_spmu_wicval, m_spm_wicval, year) {
  march_spm(m_spmu_wicval, m_spm_wicval, year)
}
recode_spmmortgage_census_march <- function(m_spmu_tenmortstatus, m_spm_tenmortstatus, year) {
  march_spm(m_spmu_tenmortstatus, m_spm_tenmortstatus, year)
}
# SPM unit weight, in hundredths
recode_spmwgt_census_march <- function(m_spmu_weight, m_spm_weight, year) {
  march_spm(m_spmu_weight, m_spm_weight, year) / 100
}
# family type: 2010-2013 codes 2 and 3 swapped onto the 2014 codes (4 is unused)
# Notes:
# - 2010-2014 "Unrelated individuals" includes individuals in new SPM unit
recode_spmfamtype_census_march <- function(m_spmu_newfam, m_spm_famtype, year) {
  yr <- unique(year)
  if (yr >= 2010 && yr <= 2013) {
    return(c(1, 4, 3, NA, 5)[match(m_spmu_newfam, 1:5)])
  }
  march_spm(m_spmu_newfam, m_spm_famtype, year)
}
