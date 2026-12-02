# Census ASEC raw parsing (R/read/census_march.R), replacing process_rawmarch.ado

test_that("March dictionaries keep entries without a label", {
  dct <- withr::local_tempfile(fileext = ".dct")
  writeLines(
    c(
      "infile dictionary  {",
      "_column(1   )   byte hrecord     %1f                                         ",
      "_column(2   )   long h_seq       %5f \"Household sequence number\"             ",
      "_column(7   ) double a_hrspay    %4.2f \"How much per hour?\"",
      "_column(11  )   str2 code        %2s",
      "}"
    ),
    dct
  )
  d <- parse_asec_dictionary(dct)
  expect_equal(d$varname, c("hrecord", "h_seq", "a_hrspay", "code"))
  expect_equal(d$end, c(1, 6, 10, 12))
  expect_equal(d$decimals, c(0, 0, 2, 0))
  expect_equal(d$type, c("numeric", "numeric", "numeric", "string"))
})

test_that("persons get their household and family lines' fields, as the NBER do files leave them", {
  dir <- withr::local_tempdir()
  # household fields at 2-3, family at 2-3 (fam), person at 2-3 (age) and 4-7 (pay, 2 decimals)
  writeLines(
    c(
      "_column(1   )   byte hrecord     %1f",
      "_column(2   )   byte hh          %2f",
      "_column(1   )   byte frecord     %1f",
      "_column(2   )   byte fam         %2f",
      "_column(1   )   byte precord     %1f",
      "_column(2   )   byte age         %2f",
      "_column(4   ) double pay         %4.2f"
    ),
    file.path(dir, "test.dct")
  )
  writeLines(
    c(
      "replace hh = hh[_n-1]  if  hrecord>1",
      "replace fam = fam[_n-1]  if  precord==3",
      "replace hrecord = 1",
      "keep if precord==3"
    ),
    file.path(dir, "test.do")
  )
  writeLines(
    c("111", "221", "3301250", "330-001", "222", "33100", "112", "113", "223", "34000"),
    file.path(dir, "raw.dat")
  )
  d <- read_asec_hierarchical(file.path(dir, "raw.dat"), "test", dir)
  expect_equal(nrow(d), 4)
  expect_equal(d$hh, c(11, 11, 11, 13)) # the household line before each person
  expect_equal(d$fam, c(21, 21, 22, 23)) # the family line before each person
  expect_equal(d$age, c(30, 30, 31, 40))
  # implied decimals; a missing code "-001" reads as -0.01, as Stata's infile does
  expect_equal(d$pay, c(12.5, -0.01, 0, 0))
  expect_true(all(d$hrecord == 1))
})

test_that("a do file without household or family lists stops the parse", {
  do <- withr::local_tempfile(fileext = ".do")
  # written with spaces around >: the household list would come back empty
  writeLines(
    c("replace hh = hh[_n-1]  if  hrecord > 1", "replace fam = fam[_n-1]  if  precord==3"),
    do
  )
  expect_error(asec_carry_lists(do), "no household fields")
  writeLines("replace hh = hh[_n-1]  if  hrecord>1", do)
  expect_error(asec_carry_lists(do), "no family fields")
})

test_that("every NBER March do file yields both lists", {
  dicts <- list.files(
    test_path("../../../code/dictionaries"),
    pattern = "^cpsmar(9[89]|[0-9]{2}|20[0-9]{2}t?)\\.do$",
    full.names = TRUE
  )
  dicts <- dicts[
    as.integer(sub("^cpsmar(\\d+)t?\\.do$", "\\1", basename(dicts))) %in% c(98:99, 0:12, 2013:2018)
  ]
  expect_gte(length(dicts), 22)
  for (d in dicts) {
    lists <- asec_carry_lists(d)
    expect_gt(length(lists$household), 100, label = basename(d))
    expect_gt(length(lists$family), 50, label = basename(d))
  }
})

test_that("merges keep the master's values where both tables have a column", {
  master <- tibble::tibble(h_seq = c(2, 1), x = c("a", "b"), y = c(1, 2))
  using <- tibble::tibble(h_seq = c(1, 2), y = c(9, 9), z = c(10, 20))
  out <- stata_merge(master, using, "h_seq")
  expect_equal(out$y, c(1, 2))
  expect_equal(out$z, c(20, 10))
  expect_error(stata_merge(master, using[1, ], "h_seq"), "unmatched")
  expect_equal(sort_by_keys(out, "h_seq")$x, c("b", "a"))
})

test_that("destring and CSV import follow Stata's rules", {
  d <- destring_all(tibble::tibble(a = c("1", " 2", ""), b = c("1", "x", "")))
  expect_equal(d$a, c(1, 2, NA))
  expect_equal(d$b, c("1", "x", ""))
  csv <- withr::local_tempfile(fileext = ".csv")
  writeLines(c("PERIDNUM,WGT,N,TXT", "0012,485.99,3,a", "0034,1.5,,b"), csv)
  d <- read_census_csv(csv, string_first = TRUE)
  expect_equal(names(d), c("peridnum", "wgt", "n", "txt"))
  expect_equal(d$peridnum, c("0012", "0034"))
  # decimals are stored as float (import delimited's default)
  expect_equal(d$wgt, float_round(c(485.99, 1.5)))
  expect_false(d$wgt[1] == 485.99)
  expect_equal(d$n, c(3, NA))
  expect_equal(d$txt, c("a", "b"))
})

test_that("each Census March year lists the raw files it reads", {
  config <- list(paths = list(census_march = "raw", dictionaries = "dicts"))
  expect_true(all(
    c("raw/mar98supp.zip", "dicts/cpsmar98.dct", "dicts/cpsmar98.do", "raw/hi_pu_xtrct98.dta") %in%
      census_march_files(1998, config)
  ))
  expect_true("raw/chip2001pub.zip" %in% census_march_files(2001, config))
  expect_false("raw/mar01supp.zip" %in% census_march_files(2001, config))
  f2014 <- census_march_files(2014, config)
  expect_true(all(
    c(
      "raw/asec2014_pubuse_tax_fix_5x8_2017.zip",
      "raw/spmresearch2013_trad.dta",
      "raw/asec14_currcov_extract_trad.dat"
    ) %in%
      f2014
  ))
  expect_true("raw/asec2018_bridge_csv.zip" %in% census_march_files(2018, config))
  expect_equal(
    census_march_files(2025, config),
    c("raw/asecpub25csv.zip", "raw/CPS_ASEC_ASCII_REPWGT_2025_V2025.ZIP")
  )
})
