# Census Basic and ORG recodes (1994+): the earnings questions (ORG) and the
# hours and flags behind them: paid hourly, usual hours, hourly and weekly
# pay, top-code and allocation flags, overtime, tips and commissions. The
# wage stage (R/wages/) adjusts these. These are the census_basic source in variable_functions.csv, split by
# topic across recode/census_basic/; each function's arguments are the
# columns it reads (see R/core/registry.R). Variables every source computes
# alike are in recode/all_sources/.

# --- paidhre (generate_paidhre.do), Census era Basic Monthly 1994+ --------
recode_paidhre <- function(peernhry) {
  dplyr::case_when(
    peernhry == 2 ~ 0,
    peernhry == 1 ~ 1,
    TRUE ~ NA_real_
  )
}

# --- hoursu1 (generate_hoursu1.do), Census era Basic Monthly 1994+ --------
recode_hoursu1 <- function(pehrusl1) {
  hoursu1 <- as.numeric(pehrusl1)
  dplyr::if_else(hoursu1 < 0, NA_real_, hoursu1)
}

# --- hoursvary1 (generate_hoursvary1.do): see hours_vary() in
# R/recode/census_basic/labor.R ---
recode_hoursvary1 <- function(pehrusl1) hours_vary(pehrusl1)

# --- hoursuint (generate_hoursuint.do): interval-coded usual hours (1-8) --
recode_hoursuint <- function(prhrusl) {
  hoursuint <- as.numeric(prhrusl)
  dplyr::if_else(hoursuint < 1, NA_real_, hoursuint)
}

# --- hoursuorg (generate_hoursuorg.do): backfilled with hoursu1 for ORG
# rotations when peernhro is missing/non-positive --------------------------
recode_hoursuorg <- function(peernhro, hoursu1, minsamp) {
  raw <- as.numeric(peernhro)
  hoursuorg <- dplyr::if_else(
    (is.na(raw) | raw <= 0) & (minsamp == 4 | minsamp == 8),
    hoursu1,
    raw
  )
  dplyr::if_else(hoursuorg < 0, NA_real_, hoursuorg)
}

# --- earnhour (generate_earnhour.do): hourly workers' reported rate ------
# prernhly (...-2021m2) / pternhly (2021m3+), raw column renamed mid-2021.
# Notes:
# - For hourly workers only; excludes overtime, tips, commissions
# - Top-code 1985-2002, < 20 usual hours: 99.99
# - Top-code 1985-2002, 20+ usual hours: 1923.07/(usual hours)
# - Top-code 2003-present, < 29 usual hours: 99.99
# - Top-code 2003-present, 29+ usual hours: 2885.07/(usual hours)
recode_earnhour <- function(year, month, prernhly, pternhly) {
  earnhour <- dplyr::if_else(
    year < 2021 | (year == 2021 & month <= 2),
    as.numeric(prernhly),
    as.numeric(pternhly)
  )
  dplyr::if_else(earnhour < 0, NA_real_, earnhour)
}

# --- weekpay_noadj (generate_weekpay_noadj.do): raw weekly earnings ------
# prernwa (...-2021m2) / pternwa (2021m3+), same rename boundary as earnhour.
recode_weekpay_noadj <- function(year, month, prernwa, pternwa) {
  weekpay_noadj <- dplyr::if_else(
    year < 2021 | (year == 2021 & month <= 2),
    as.numeric(prernwa),
    as.numeric(pternwa)
  )
  dplyr::if_else(weekpay_noadj < 0, NA_real_, weekpay_noadj)
}

# --- wage_noadj (generate_wage_noadj.do) -----------------------------------
# earnhour for hourly workers; weekpay_noadj/hoursu1 for nonhourly. Guard
# div-by-zero/NA explicitly -- Stata's x/0 is missing, R's is Inf.
# Notes:
# - Approximates NBER's recommended wage variable
recode_wage_noadj <- function(paidhre, earnhour, weekpay_noadj, hoursu1) {
  wage2 <- dplyr::if_else(
    paidhre == 0 & !is.na(hoursu1) & hoursu1 > 0,
    weekpay_noadj / hoursu1,
    NA_real_
  )
  wage2 <- dplyr::if_else(wage2 < 0, NA_real_, wage2, missing = wage2)
  dplyr::if_else(paidhre == 1, earnhour, wage2)
}

# --- ptwk: BLS top-code flag for weekly earnings, 2023m4+ (raw, used by tc_weekpay)
recode_ptwk <- function(ptwk) as.numeric(ptwk)

# --- tc_weekpay (generate_tc_weekpay.do) -------------------------------------
# The script tests `weekpay`, which doesn't exist yet at that point; Stata
# abbreviates it to weekpay_noadj (see DEVIATIONS.md). Fixed ceiling until
# 2023m3 ($1,923 through 1997; 2884.60 rather than 2884.61 to avoid float
# precision issues), then the BLS flag ptwk.
recode_tc_weekpay <- function(weekpay_noadj, ptwk, year, month) {
  ceiling <- dplyr::if_else(year <= 1997, 1923, 2884.60)
  tc <- dplyr::if_else(weekpay_noadj >= ceiling, 1, 0)
  dplyr::if_else(ym(year, month) >= ym(2023, 4) & !is.na(weekpay_noadj), as.numeric(ptwk), tc)
}

# --- allocation and top-code flags (generate_a_weekpay/a_earnhour/tc_earnhour.do)
# BLS allocation flags start 1995m9; `weekpay` is weekpay_noadj, as in tc_weekpay
allocated <- function(amount, flag, year, month) {
  has_amount <- ym(year, month) >= ym(1995, 9) & !is.na(amount) & amount > 0
  dplyr::case_when(has_amount & flag == 1 ~ 1, has_amount ~ 0, TRUE ~ NA_real_)
}
recode_a_weekpay <- function(weekpay_noadj, prwernal, year, month) {
  allocated(weekpay_noadj, prwernal, year, month)
}
recode_a_earnhour <- function(earnhour, prhernal, year, month) {
  allocated(earnhour, prhernal, year, month)
}
recode_tc_earnhour <- function(earnhour, pthr) {
  dplyr::if_else(is.na(earnhour), NA_real_, as.numeric(pthr))
}

# --- overtime, tips and commissions (generate_otcrec/otcamt.do), hourly workers
recode_otcrec <- function(paidhre, peernuot) {
  dplyr::case_when(
    paidhre == 1 & peernuot == 2 ~ 0,
    paidhre == 1 & peernuot == 1 ~ 1,
    TRUE ~ NA_real_
  )
}
# weekly amount: peern, renamed ptern from 2024m6
recode_otcamt <- function(paidhre, otcrec, peern, ptern, year, month) {
  amount <- dplyr::if_else(ym(year, month) <= ym(2024, 5), as.numeric(peern), as.numeric(ptern))
  otcamt <- dplyr::if_else(paidhre == 1 & otcrec == 1, amount, NA_real_)
  nonnegative(otcamt)
}

# --- wageotc_noadj (generate_wageotc_noadj.do) ------------------------------
# Hourly workers' rate plus overtime/tips/commissions per hour; nonhourly
# workers get wage_noadj. The script checks peernhro but divides by hoursuorg,
# which equals peernhro whenever that check passes.
# Notes:
# - Covers only hourly workers who report hourly rate of pay
recode_wageotc_noadj <- function(
  paidhre,
  earnhour,
  otcrec,
  otcamt,
  peernhro,
  hoursuorg,
  wage_noadj
) {
  with_otc <- paidhre == 1 &
    otcrec == 1 &
    !is.na(otcamt) &
    otcamt > 0 &
    peernhro > 0 &
    peernhro <= 99
  wageotc <- dplyr::case_when(
    paidhre == 1 ~ earnhour,
    paidhre == 0 ~ wage_noadj,
    TRUE ~ NA_real_
  )
  wageotc <- stata_replace(wageotc, with_otc, earnhour + otcamt / hoursuorg)
  dplyr::if_else(wageotc < 0, NA_real_, wageotc)
}
