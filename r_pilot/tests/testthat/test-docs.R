# Docs metadata (R/docs/docs.R): availability computed from the extracts

# data months from first to last (inclusive), minus any skipped months
months_between <- function(from, to, skip = character()) {
  ym <- seq(from[1] * 12 + from[2] - 1, to[1] * 12 + to[2] - 1)
  d <- tibble::tibble(year = ym %/% 12, month = ym %% 12 + 1)
  d[!paste0(d$year, "m", d$month) %in% skip, ]
}

test_that("availability reads like variables_groups.csv", {
  m <- months_between(c(1979, 1), c(2026, 10))
  ym <- m$year * 12 + m$month
  at <- function(y, mo) y * 12 + mo
  expect_equal(availability_text(m, rep(TRUE, nrow(m))), "All years")
  expect_equal(availability_text(m, rep(FALSE, nrow(m))), "")
  # a later start: whole years show the year, mid-year starts the month
  expect_equal(availability_text(m, ym >= at(1989, 1)), "1989 - present")
  expect_equal(availability_text(m, ym >= at(2022, 10)), "2022m10 - present")
  # a gap, as for the ORG earnings variables
  expect_equal(
    availability_text(m, ym <= at(1993, 12) | ym >= at(1995, 9)),
    "1979 - 1993, 1995m9 - present"
  )
  # ending mid-year, and a single year
  expect_equal(availability_text(m, ym >= at(2003, 1) & ym <= at(2012, 1)), "2003 - 2012m1")
  expect_equal(availability_text(m, ym >= at(1989, 1) & ym <= at(1989, 12)), "1989")
})

test_that("months without data never break a span", {
  # October 2025 was not collected: a variable available around it is one span
  m <- months_between(c(2024, 1), c(2026, 10), skip = "2025m10")
  expect_equal(availability_text(m, rep(TRUE, nrow(m))), "All years")
  ym <- m$year * 12 + m$month
  expect_equal(availability_text(m, ym >= 2025 * 12 + 11), "2025m11 - present")
})

test_that("March and May show years only", {
  m <- tibble::tibble(year = 1962:2026, month = 3)
  expect_equal(availability_text(m, m$year >= 1971), "1971 - present")
  expect_equal(availability_text(m, m$year != 2012 & m$year >= 2003), "2003 - 2011, 2013 - present")
  may <- tibble::tibble(year = 1973:1981, month = 5)
  expect_equal(availability_text(may, may$year <= 1979), "1973 - 1979")
})

# the months table of one year's summary
months_fun <- function(x, sample) summary_table(summarise_year(x, sample), "months")

test_that("availability per year treats empty strings as missing", {
  x <- tibble::tibble(year = 2020, month = c(1, 1, 2), a = c(NA, 1, NA), s = c("", "x", ""))
  a <- months_fun(x, "basic")
  expect_equal(a$available[a$variable == "a"], c(TRUE, FALSE))
  expect_equal(a$available[a$variable == "s"], c(TRUE, FALSE))
  # missing counts per month, for the required-variables gate
  expect_equal(a$n[a$variable == "s"], c(2L, 1L))
  expect_equal(a$n_missing[a$variable == "s"], c(1L, 1L))
  expect_equal(a$n_missing[a$variable == "year"], c(0L, 0L))
  expect_equal(unique(a$sample), "basic")
  expect_equal(nrow(summarise_year(x[0, ], "org")), 0)
})

test_that("a sample that ended shows its last year, not present", {
  may <- tibble::tibble(year = 1973:1981, month = 5)
  expect_equal(availability_text(may, may$year >= 1977, latest_year = 2026), "1977 - 1981")
  expect_equal(availability_text(may, may$year != 1980, latest_year = 2026), "1973 - 1979, 1981")
})

test_that("year and month get availability too", {
  x <- tibble::tibble(year = 2020, month = c(1, 2), a = c(NA, 1))
  a <- months_fun(x, "basic")
  expect_setequal(unique(a$variable), c("year", "month", "a"))
  expect_true(all(a$available[a$variable %in% c("year", "month")]))
})

test_that("overrides replace or blank the computed text", {
  dir <- withr::local_tempdir()
  hidden <- file.path(dir, "overrides.csv")
  writeLines(
    c("variable,sample,text,reason", "wage,basic,,earnings", "wage,org,1990 - present,later start"),
    hidden
  )
  registry <- tibble::tibble(
    variable = "wage",
    label = "Hourly wage",
    group = "income",
    export = TRUE
  )
  a <- tibble::tibble(
    sample = c("basic", "org"),
    year = 2020L,
    month = 1L,
    variable = "wage",
    available = TRUE
  )
  v <- build_docs_variables(registry, a, hidden)
  expect_equal(v$group, "income")
  expect_equal(v$basic, "")
  expect_equal(v$org, "1990 - present")
})

test_that("variables with one value for everyone in a year are flagged", {
  extract <- tibble::tibble(
    year = 2010L,
    month = c(3L, 3L, 3L),
    flag = c(0, 0, NA),
    varies = c(1, 2, 3),
    empty = NA_real_,
    text = c("a", "a", "")
  )
  a <- summary_table(summarise_year(extract, "march"), "variables")
  constant <- dplyr::distinct(a, variable, constant_value)
  expect_equal(constant$constant_value[constant$variable == "flag"], "0")
  expect_equal(constant$constant_value[constant$variable == "text"], "a")
  expect_true(is.na(constant$constant_value[constant$variable == "varies"]))
  expect_true(is.na(constant$constant_value[constant$variable == "empty"]))
  # the report lists each value with its years as spans
  two_years <- dplyr::bind_rows(a, dplyr::mutate(a, year = 2011L), dplyr::mutate(a, year = 2013L))
  report <- constant_values_report(two_years)
  expect_equal(report$years[report$variable == "flag"], "2010-2011, 2013")
})
