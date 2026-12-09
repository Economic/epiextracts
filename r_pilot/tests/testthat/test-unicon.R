test_that("each year runs one source's functions", {
  expect_equal(data_source(c(1980, 1993)), "unicon_basic")
  expect_equal(data_source(c(1994, 2026)), "census_basic")
  expect_equal(data_source(numeric(0)), "census_basic")
  expect_error(data_source(c(1993, 1994)), "mixes")
})

test_that("cached file names give the year, month and Stata's file flags", {
  dir <- tempfile()
  dir.create(dir)
  arrow::write_parquet(tibble::tibble(u_age = 30), file.path(dir, "1980_02.parquet"))
  arrow::write_parquet(tibble::tibble(u_age = 40), file.path(dir, "org_1980_02.parquet"))
  arrow::write_parquet(tibble::tibble(u_age = 50), file.path(dir, "1985_02.parquet"))
  d <- read_raw_year(
    file.path(dir, c("1980_02.parquet", "org_1980_02.parquet", "1985_02.parquet")),
    "u_age"
  )
  expect_equal(d$file_year, c(1980, 1980, 1985))
  # earnings data: separate ORG files, and basic files from 1982
  expect_equal(d$earnerinfo, c(0, 1, 1))
  expect_equal(d$basicfile, c(1, 0, 1))
})

test_that("values beyond float range are stored as missing, as Stata stores them", {
  expect_equal(stata_store(c(1.5, 1.749801e98, NA)), c(1.5, NA, NA))
  expect_equal(stata_store("a"), "a")
})

test_that("Unicon-era rules", {
  # spneth is text ("A" = not reported) through 1988
  expect_equal(recode_hispanic_unicon(c("1", "A", "8", NA)), c(1, 0, 0, 0))
  # race: 3 is other through 1988; 1989+ has 5 categories
  expect_equal(recode_wbho_unicon(c(3, 5), c(1988, 1990), hispanic = c(0, 0)), c(4, 4))
  expect_equal(recode_wbho_unicon(5, 1988, hispanic = 0), NA_real_)
  # geography is missing before 1978; state 3 in 1985m4 isn't a state
  geocodes <- tibble::tibble(
    statefips = c(9, 23),
    statecensus = c(16, 11),
    division = 1,
    region = 1
  )
  expect_equal(
    recode_statefips_unicon(c(16, 16, 3, 11), c(1977, 1978, 1985, 1985), c(1, 1, 4, 4), geocodes),
    c(NA, 9, NA, 23)
  )
  # union items only in the years they were asked
  expect_equal(
    recode_union_unicon(
      unmem = c(1, 1),
      uncov = c(NA, NA),
      year = c(1983, 1984),
      earnerinfo = 1,
      basicfile = 1
    ),
    c(NA, 1)
  )
  # wage for nonhourly workers: weekly pay over hours at that job; Stata's x/0 is missing
  expect_equal(
    recode_wage_noadj_unicon(
      paidhre = c(0, 0, 1),
      earnhour = c(NA, NA, 8),
      weekpay_noadj = c(400, 400, NA),
      hoursuorg = c(40, 0, NA)
    ),
    c(10, NA, 8)
  )
  # allocation from 1989: flag 1-8, or the edited and reported values differ
  expect_equal(
    recode_a_weekpay_unicon(
      c(500, 500, 500),
      u_aernwk = c(0, 0, 3),
      u_ernwk = c(500, 500, 500),
      u_ernwkx = c(500, 499, 500),
      year = c(1990, 1990, 1990)
    ),
    c(0, 1, 1)
  )
  # 1989-1993 Armed Forces records (rectyp 4) keep famwgt only when it is the
  # household weight; civilians and other years unchanged
  expect_equal(
    recode_famwgt_unicon(
      u_famwgt = c(150000, 15230000, 15230000, 15230000),
      u_hhwgt = c(150000, 162302, 162302, NA),
      u_rectyp = c(4, 4, 1, 4),
      year = c(1991, 1991, 1991, 1988)
    ),
    c(1500, NA, 152300, 152300)
  )
})

test_that("1978-1993 files order the state columns as Stata wrote them", {
  cols <- export_columns(registry, "basic", 1985)
  expect_lt(match("statefips", cols), match("division", cols))
  expect_gt(match("statecensus", cols), match("region", cols))
  expect_equal(export_columns(registry, "basic", 1977), export_columns(registry, "basic"))
  expect_equal(export_columns(registry, "basic", 2005), export_columns(registry, "basic"))
})

test_that("May rules", {
  # May union items are coded 0 = yes; coverage starts in 1977; union missing through 1976
  expect_equal(recode_unmem_may(c(0, 1, NA)), c(1, 0, NA))
  expect_equal(recode_uncov_may(c(0, 0), c(1976, 1977)), c(NA, 1))
  expect_equal(recode_union_may(c(1, 1), c(NA, NA), c(1976, 1977)), c(NA, 1))
  # paid hourly: hourpd (0 = yes) through 1978, _ernpdh after
  expect_equal(recode_paidhre_may(c(0, NA), c(NA, 1), c(1, 1), c(1978, 1979)), c(1, 1))
  # May earnings only for the employed (last-job and June-matched answers dropped)
  expect_equal(recode_paidhre_may(c(0, 0, 0), NA, c(1, 0, NA), rep(1975, 3)), c(1, NA, NA))
  expect_equal(recode_earnhour_may(c(350, 350), NA, c(1, 0), c(1975, 1975)), c(3.5, NA))
  expect_equal(recode_weekpay_noadj_may(NA, c(500, 500), c(1, 0), c(1979, 1979)), c(500, NA))
  # 1980 May earnings are missing; earlier nonhourly wages use the May hours question
  expect_equal(recode_weekpay_noadj_may(c(NA, NA), c(500, 500), c(1, 1), c(1980, 1981)), c(NA, 500))
  expect_equal(
    recode_wage_noadj_may(
      paidhre = c(0, 0, 1),
      earnhour = c(NA, NA, 5),
      weekpay_noadj = c(400, 400, NA),
      hoursumay = c(40, NA, NA),
      hoursuorg = c(NA, 20, NA),
      year = c(1977, 1981, 1980)
    ),
    c(10, 20, NA)
  )
  # May files are supplement files: earnings data, not basic monthly
  dir <- tempfile()
  dir.create(dir)
  arrow::write_parquet(tibble::tibble(u_age = 30), file.path(dir, "may_1975_05.parquet"))
  d <- read_raw_year(file.path(dir, "may_1975_05.parquet"), "u_age")
  expect_equal(c(d$file_year, d$file_month, d$earnerinfo, d$basicfile), c(1975, 5, 1, 0))
  # March files: no earnings data ($earnerinfo 0), not basic monthly
  arrow::write_parquet(tibble::tibble(u_age = 30), file.path(dir, "march_1975_03.parquet"))
  d <- read_raw_year(file.path(dir, "march_1975_03.parquet"), "u_age")
  expect_equal(c(d$file_year, d$file_month, d$earnerinfo, d$basicfile), c(1975, 3, 0, 0))
})

test_that("March rules for the shared variables", {
  geocodes <- build_state_geocodes(file.path(repo_dir, "suppdata/state_geocodes.csv"))
  # 1962 has no geography; 1963-1967 Unicon codes to FIPS; 1968-1976 small states grouped; 1977+ Census codes
  expect_equal(
    recode_statefips_unicon_march(c(1, 89), c(1962, 1962), geocodes),
    c(NA_real_, NA_real_)
  )
  expect_equal(recode_statefips_unicon_march(c(1, 89), c(1965, 1965), geocodes), c(23, 6))
  expect_equal(
    recode_statefips_unicon_march(c(19, 99, 12), rep(1970, 3), geocodes),
    c(101, 111, 12)
  )
  expect_equal(recode_statefips_unicon_march(c(19, 99), c(1975, 1975), geocodes), c(112, 119))
  expect_equal(recode_statefips_unicon_march(c(11, 93), c(1990, 1990), geocodes), c(23, 6))
  expect_equal(recode_statecensus(c(101, 23), geocodes), c(101, 11))
  # 1998-2000 Census state code, then FIPS
  expect_equal(recode_statefips_census_march(c(11, 93), NA, c(1999, 1999), geocodes), c(23, 6))
  expect_equal(recode_statefips_census_march(NA, c(23, 6), c(2005, 2005), geocodes), c(23, 6))
  # metstat: citystat codes change in 1968
  expect_equal(recode_metstat_unicon_march(c(0, 1, 2), NA, rep(1965, 3)), c(1, 1, 0))
  expect_equal(recode_metstat_unicon_march(c(1, 2, 3), NA, rep(1970, 3)), c(1, 1, 0))
  # 1962 race codes go through the 1963 rules in wbho (white missing); Hispanic overrides
  expect_equal(recode_wbho_unicon_march(c(0, 1, 2), rep(1962, 3), c(0, 0, 0)), c(NA, 1, 2))
  expect_equal(recode_wbho_unicon_march(c(1, 5, 1), rep(1990, 3), c(0, 0, 1)), c(1, 4, 3))
  expect_equal(recode_raceorig_unicon_march(c(0, 1, 2), rep(1962, 3)), c(1, 2, 0))
  # wbhom: March 2012 is outside both windows
  expect_equal(recode_wbhom_census_march(c(1, 1), c(2011, 2012), c(3, 3), c(0, 0)), c(1, NA))
  # unguarded comparisons treat missing as larger than any number
  expect_equal(recode_wbo_only_census_march(c(1, 4, NA), NA, rep(2000, 3)), c(1, 3, 3))
  # hours vary only where the item has a -4 code (1998-2001, 2016 on); a 0 before 2016 is missing
  expect_equal(march_hours_vary(c(-4, 40, 0, -1), rep(2016, 4)), c(1, 0, 0, NA))
  expect_equal(march_hours_vary(c(-4, 40, 0, -1), rep(1999, 4)), c(1, 0, NA, NA))
  expect_equal(march_hours_vary(c(40, 0), c(2010, 1995)), c(NA_real_, NA_real_))
  # usual hours: 0 is missing before 2016 (not in universe or hours vary), an answer from 2016
  expect_equal(march_usual_hours(c(0, 40, -1, 0), c(1987, 1987, 2016, 2016)), c(NA, 40, NA, 0))
  expect_equal(recode_hoursut_census_march(c(0, 35), c(2005, 2005)), c(NA, 35))
  expect_equal(recode_hoursut_unicon_march(c(0, 35, 40), c(1990, 1990, 1978)), c(NA, 35, NA))
  # hoursuorg: everyone's hours to 1994, from 1995 the earnings sample row by row
  expect_equal(recode_hoursuorg_unicon_march(c(40, 40), c(0, NA), c(1994, 1994)), c(40, 40))
  # ...but a 0 (outside the earnings sample before 1995, or hours vary) is missing
  expect_equal(recode_hoursuorg_unicon_march(c(0, 40), c(0, 1), c(1987, 1987)), c(NA, 40))
  expect_equal(
    recode_hoursuorg_unicon_march(c(40, 35, 30), c(1, 0, NA), rep(1995, 3)),
    c(40, NA, NA)
  )
  expect_equal(recode_hoursuorg_unicon_march(40, 1, 1978), NA_real_)
  expect_equal(recode_hoursuorg_census_march(c(40, -4, 35, 30), c(1, 1, 0, NA), rep(2005, 4)), c(40, NA, NA, NA))
  expect_equal(recode_hoursuorg_census_march(c(0, 0), c(1, 1), c(2005, 2016)), c(NA, 0))
  # educ: 1962 grdcom 6 = completed, 7 = not; 1968-1987 grdhi 1-12 first
  expect_equal(
    recode_educ_unicon_march(
      u__grdhi = c(12, 12, 18),
      u_grdhi = NA,
      u_grdcom = c(6, 7, 0),
      u_grdatn = NA,
      year = rep(1962, 3)
    ),
    c(2, 1, 5)
  )
  expect_equal(
    recode_educ_unicon_march(
      u__grdhi = c(16, 0),
      u_grdhi = c(5, 1),
      u_grdcom = c(1, 1),
      u_grdatn = NA,
      year = c(1970, 1970)
    ),
    c(4, 1)
  )
  # family income from 2019: ftot_r brackets grouped
  expect_equal(
    recode_i_faminc_census_march(NA, NA, NA, c(1, 3, 8, 20, 41), rep(2019, 5)),
    c(1, 2, 6, 11, 14)
  )
  # reason absent: 1963-1967 codes onto the 1994 codes
  expect_equal(recode_whyabsent_unicon_march(c(1, 5), NA, c(2, 2), c(1965, 1965)), c(5, 14))
  # 1962: raw 0 is own illness only for those absent from a job (_esr 2)
  expect_equal(recode_whyabsent_unicon_march(c(0, 0, 4), NA, c(2, 1, 2), rep(1962, 3)), c(5, NA, 14))
  # 1962: class 0 is private for the labor force; 100 hours is not at work
  expect_equal(recode_pubsec_unicon_march(c(0, 0, 1, 2), c(1, 7, 1, 1), rep(1962, 4)), c(0, NA, 1, 0))
  expect_equal(recode_hourslwt_unicon_march(c(100, 99, 40), rep(1962, 3)), c(0, 99, 40))
  expect_equal(recode_hourslwt_unicon_march(c(99, 40), rep(1963, 2)), c(0, 40))
})

test_that("March industry and occupation rules", {
  # armed forces / not in universe codes by era
  expect_equal(recode_indcode_unicon_march(c(44, 3), c(1962, 1962)), c(NA, 3))
  expect_equal(recode_indcode_unicon_march(c(45, 99, 0), rep(1965, 3)), c(NA, NA, 0))
  expect_equal(recode_indcode_unicon_march(c(0, 196), c(1970, 1970)), c(NA, 196))
  # 1962 and 1963-1967 industry groups differ at code 16 (durable from 1963)
  expect_equal(recode_mind16_march(c(0, 15, 16), rep(1962, 3)), c(1, 4, 4))
  expect_equal(recode_mind16_march(c(1, 16, 17), rep(1964, 3)), c(1, 3, 4))
  expect_equal(recode_mind16_march(c(196, 868), c(1969, 1969)), c(2, 12))
  expect_equal(
    recode_mind16_march(c(17, 838), c(1975, 1975)),
    recode_mind16(c(17, 838), c(1975, 1975))
  )
  # occupation: a_occ through 2002, then peioocc
  expect_equal(recode_occcode_census_march(c(0, 5), c(9, 9), c(2001, 2001)), c(NA, 5))
  expect_equal(recode_occcode_census_march(5, 4700, 2003), 4700)
  # Census recodes from 2003, each with its own floor
  # mocc03's 0 (not in universe) is missing since 2026-11-25, as in Basic
  expect_equal(recode_mocc03_census_march(c(0, 3), c(2005, 2005)), c(NA, 3))
  expect_equal(recode_mind03_census_march(c(0, 3), c(2005, 2005)), c(NA, 3))
})

test_that("March income and annual work rules", {
  # income universe: ages 14+ before 1980, 15+ after; missing age keeps the amount
  expect_equal(
    march_income_universe(c(100, 100, 100), c(14, 14, NA), c(1979, 1980, 1980)),
    c(100, NA, 100)
  )
  # weeks worked: 1963-1975 file intervals (codes down one, 9 armed forces), then grouped weeks
  expect_equal(recode_i_weeksly_unicon_march(c(1, 2, 7, 9), c(1, 1, 1, 0), rep(1970, 4)), c(NA, 1, 6, 7))
  # 1963-1965: code 9 for a civilian is outside the universe (no February match), not Armed Forces
  expect_equal(recode_i_weeksly_unicon_march(c(9, 9), c(0, 1), rep(1963, 2)), c(7, NA))
  # 1962: intervals 1-6 as is, zero weeks (0) and unmatched records (NA) missing
  expect_equal(recode_i_weeksly_unicon_march(c(0, 1, 6, NA), NA, rep(1962, 4)), c(NA, 1, 6, NA))
  expect_equal(recode_i_weeksly_unicon_march(c(0, 13, 48, 52), NA, rep(1990, 4)), c(NA, 1, 5, 6))
  expect_equal(recode_weeksly_census_march(c(0, 52, 53)), c(NA, 52, NA))
  # class of worker last year: four classes through 1975 (1962 from 0); 1988-1989 civilians who worked
  expect_equal(recode_cowly_unicon_march(c(0, 1, 2, 3), NA, NA, rep(1962, 4)), c(1, 8, 6, 7))
  expect_equal(recode_cowly_unicon_march(c(2, 2), c(1, 2), c(1, 1), c(1988, 1988)), c(2, NA))
  # weeks looking: codes 1-6 down one; 0 when no weeks looking (from 1998)
  expect_equal(recode_lookdurly_census_march(c(1, 3, 7), c(5, 0, 5)), c(0, 0, NA))
  # integer-created variables beyond a long stay full precision; others are stored as float
  expect_equal(store_values(c(9451204315, 1), integer = TRUE), c(9451204315, 1))
  expect_false(store_values(9451204315) == 9451204315)
  # cents stay float unless the column is listed as stored double (March 2011 SPM)
  expect_false(store_values(c(0.1, 1.5), integer = TRUE)[1] == 0.1)
  expect_equal(store_values(c(0.1, 1.5), keep_double = TRUE), c(0.1, 1.5))
  expect_equal(stata_storage_type(c(0.1, 1.5), integer = TRUE), "double")
  expect_equal(stata_storage_type(float_round(c(0.1, 1.5)), integer = TRUE), "float")
  # whole numbers beyond a long: double only for integer-created variables
  expect_equal(stata_storage_type(c(1, 9451204315), integer = TRUE), "double")
  expect_equal(stata_storage_type(c(1, 9451204315)), "float")
})

test_that("March health insurance, housing and poverty rules", {
  # any coverage: a logical OR, missing items count as not covered
  expect_equal(
    recode_hicovly1_unicon_march(c(1, NA, 2), NA, NA, NA, c(NA, NA, 2), c(NA, NA, 1), rep(1990, 3)),
    c(1, 0, 1)
  )
  expect_equal(recode_hicovly1_unicon_march(1, NA, NA, NA, NA, NA, 1985), NA_real_)
  # 2014: traditional questionnaire in hicovly3, redesigned in hicovly4
  expect_equal(recode_hicovly3_census_march(c(1, 1), NA, NA, NA, c(0, 1), c(2014, 2014)), c(1, NA))
  expect_equal(recode_hicovly4_census_march(c(1, 1), NA, NA, NA, c(0, 1), c(2014, 2014)), c(NA, 1))
  # other coverage from 1995 adds Indian Health Service
  expect_equal(recode_higotherly_unicon_march(c(2, 2, 1), c(0, 1, 0), rep(1996, 3)), c(0, 1, 1))
  # Medicaid 1988-1994 also counts children's Medicaid
  expect_equal(recode_himcaidly_unicon_march(c(2, 2), c(1, 2), c(1990, 1990)), c(1, 0))
  # premium paid: 1980 and 1995 code it 1/2, other years 1-2/3
  expect_equal(recode_hiownpaidly_unicon_march(c(1, 2), c(1995, 1995)), c(1, 0))
  expect_equal(recode_hiownpaidly_unicon_march(c(2, 3), c(1996, 1996)), c(1, 0))
  # poverty universe: missing famdesc counts as above the cutoff, missing age doesn't
  expect_equal(
    recode_offpovuniverse_unicon_march(c(6, NA, 6), NA, c(10, 10, NA), rep(1970, 3)),
    c(0, 0, 1)
  )
  # households with a related subfamily: primary family's income for its and the subfamily's members
  d <- tibble::tibble(x = c(500, 100, 300), famtype = c(1, 3, 5), univ = 1, h = "a", s = 1)
  expect_equal(
    recode_offfaminc_census_march(d$x, d$famtype, d$univ, d$h, d$s, rep(2000, 3)),
    c(500, 500, 300)
  )
  expect_equal(
    recode_offpov_march(c(100, 200, NA), c(150, 150, 150), c(1, 1, 1), rep(2000, 3)),
    c(1, 0, NA)
  )
  # povlev 1972-1975: recomputed as threshold < income in related-subfamily households
  expect_equal(
    recode_povlev_unicon_march(
      c(1, 1),
      c(1, 0),
      NA,
      c(200, 200),
      c(100, 100),
      c(1, 1),
      c("a", "b"),
      c(1, 2),
      c(1973, 1973)
    ),
    c(1, 0)
  )
  # SPM family type 2010-2013 onto the 2014 codes
  expect_equal(recode_spmfamtype_census_march(1:5, NA, rep(2012, 5)), c(1, 4, 3, NA, 5))
  expect_equal(recode_spmwgt_census_march(NA, 12345, 2020), 123.45)
  expect_equal(march_hhtype_detail(c(2, 3, 4, 5)), c(2, 3, 3, 4))
})

test_that("March veteran is missing in 1962 and 1963 and coded from 1964", {
  # 1963's vet (codes 2, 7, 9) isn't veteran status: missing, as in 1962
  expect_equal(recode_veteran_unicon_march(c(3, 5), c(2, 7), c(1, 1), c(1963, 1963)), c(NA_real_, NA_real_))
  expect_equal(recode_veteran_unicon_march(0, 0, 1, 1962), NA_real_)
  # 1964-1967: _vet 1-8 veteran (vet 5, peacetime before June 1950, included),
  # vet 6 not, vet 9 missing
  expect_equal(
    recode_veteran_unicon_march(c(3, 6, 8, 5), c(2, 6, 5, 9), c(1, 1, 1, 1), rep(1964, 4)),
    c(1, 0, 1, NA)
  )
  # from 1968: _vet 6 not; armed forces missing
  expect_equal(recode_veteran_unicon_march(c(2, 6, 3), c(1, 6, 2), c(1, 1, 2), rep(1970, 3)), c(1, 0, NA))
})

test_that("March hispanic is missing before 1971 and race variables don't change", {
  expect_equal(recode_hispanic_unicon_march(c(0, 0), c(1965, 1965)), c(NA_real_, NA_real_))
  expect_equal(recode_hispanic_unicon_march(c(1, 8, 9), rep(1975, 3)), c(1, 0, NA))
  # a missing hispanic leaves wbho as race alone
  expect_equal(recode_wbho_unicon_march(c(1, 2, 3), rep(1965, 3), rep(NA_real_, 3)), c(1, 2, 4))
})
