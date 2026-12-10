# a required list for two samples, written to a temporary file
required_file_fun <- function() {
  path <- tempfile(fileext = ".csv")
  readr::write_csv(
    tibble::tibble(
      sample = c("basic", "basic", "march"),
      variable = c("age", "cbsafips", "age"),
      from_year = c(2000L, 2005L, 1962L),
      max_missing = c(NA, NA, 1L)
    ),
    path
  )
  path
}

# two Basic years and one March year with complete data
extracts_fun <- function() {
  basic <- tibble::tibble(
    year = c(2004, 2004, 2005),
    month = 1,
    age = c(30, 40, 50),
    cbsafips = c(NA, 1, 2)
  )
  march <- tibble::tibble(year = 2005, month = 3, age = c(1, 2))
  list(basic = basic, march = march)
}

# summarised one year at a time, as the pipeline does
availability_fun <- function(x) {
  basic <- purrr::map(split(x$basic, x$basic$year), ~ summarise_year(.x, "basic"))
  summary_table(dplyr::bind_rows(c(basic, list(summarise_year(x$march, "march")))), "months")
}

test_that("complete required variables pass, and a variable is required only from its first year", {
  # cbsafips is missing in 2004, before its first required year
  result <- check_required_variables(availability_fun(extracts_fun()), required_file_fun())
  expect_equal(result$variables[result$sample == "basic"], 2)
  expect_equal(result$months[result$sample == "march"], 1)
})

test_that("a missing value in a required variable stops the build", {
  x <- extracts_fun()
  x$basic$cbsafips[3] <- NA
  expect_error(check_required_variables(availability_fun(x), required_file_fun()), "never missing")
})

test_that("max_missing allows that many missing people per month, and no more", {
  # March age allows 1 missing person per month
  x <- extracts_fun()
  x$march$age[1] <- NA
  expect_no_error(check_required_variables(availability_fun(x), required_file_fun()))
  x$march$age[2] <- NA
  expect_error(check_required_variables(availability_fun(x), required_file_fun()), "never missing")
})

test_that("an end year limits a row, so a span can have its own allowance", {
  # cbsafips: none missing allowed through 2004, one a month from 2005
  path <- tempfile(fileext = ".csv")
  writeLines(c("sample,variable,from_year,to_year,max_missing", "basic,cbsafips,2004,2004,", "basic,cbsafips,2005,,1"), path)
  x <- extracts_fun()
  x$basic$cbsafips <- c(1, 2, NA)
  expect_no_error(check_required_variables(availability_fun(x), path))
  x$basic$cbsafips <- c(NA, 2, 3)
  expect_error(check_required_variables(availability_fun(x), path), "never missing")
})

test_that("a required variable absent from the extract stops the build", {
  x <- extracts_fun()
  x$march$age <- NULL
  x$march$other <- 1
  expect_error(check_required_variables(availability_fun(x), required_file_fun()), "in the extract")
})

test_that("the required list names only exported variables of its sample", {
  required <- readr::read_csv(
    file.path(pilot_dir, "checks", "required_variables.csv"),
    col_types = "cciii"
  )
  # a variable's rows cover separate spans
  expect_false(anyDuplicated(required[c("sample", "variable", "from_year")]) > 0)
  expect_true(all(required$variable %in% registry$variable[registry$export]))
})

test_that("duplicated identifiers stop the build, unique ones pass", {
  x <- tibble::tibble(
    year = 1979,
    month = 5,
    hrhhid = c("a", "a", "b"),
    pulineno = c(1, 2, 1),
    age = 30
  )
  keys <- summary_table(summarise_year(x, "may"), "keys")
  expect_equal(keys$n_duplicate, 0L)
  expect_equal(check_unique_keys(keys)$rows, 3)
  x$pulineno[2] <- 1
  keys <- summary_table(summarise_year(x, "may"), "keys")
  expect_equal(keys$n_duplicate, 2L)
  expect_error(check_unique_keys(keys), "rows have unique identifiers:\n  may \\(1979; 1 month\\)")
})

test_that("values without a label are listed per variable and year", {
  x <- tibble::tibble(year = 2005, month = 3, wbho = c(1, 2, 5, NA), age = c(10, 80, 40, 3))
  variables <- summary_table(summarise_year(x, "march"), "variables")
  labels <- tibble::tibble(
    variable = c("wbho", "wbho", "age"),
    value = c(1, 2, 80),
    label = c("w", "b", "80+")
  )
  report <- unlabelled_values_report(variables, labels)
  expect_equal(report$n_unlabelled[report$variable == "wbho"], 1L)
  expect_equal(report$unlabelled[report$variable == "wbho"], "5")
  # age labels only its top code: listed, for the categorical list to leave out
  expect_equal(report$n_unlabelled[report$variable == "age"], 3L)
})

test_that("unlabelled values stop the build unless listed", {
  x <- tibble::tibble(year = 2005, month = 3, wbho = c(1, 2, 5, NA), age = c(10, 80, 40, 3))
  variables <- summary_table(summarise_year(x, "march"), "variables")
  labels <- tibble::tibble(
    variable = c("wbho", "wbho", "age"),
    value = c(1, 2, 80),
    label = c("w", "b", "80+")
  )
  allowed_fun <- function(rows) {
    path <- withr::local_tempfile(fileext = ".csv", .local_envir = parent.frame())
    writeLines(c("sample,variable,value,reason", rows), path)
    path
  }
  # age isn't coded (any value allowed, every sample); wbho's 5 isn't listed
  expect_error(
    check_labelled_values(variables, labels, allowed_fun(",age,,top code only")),
    "every value has a label.*\n  march wbho 5 \\(2005; 1 year\\)"
  )
  # listing wbho's 5 for March lets it pass; listing it for Basic doesn't
  expect_error(check_labelled_values(
    variables,
    labels,
    allowed_fun(c(",age,,top code only", "basic,wbho,5,x"))
  ))
  result <- check_labelled_values(
    variables,
    labels,
    allowed_fun(c(",age,,top code only", "march,wbho,5,x"))
  )
  expect_equal(result$variables, 1)
})

test_that("installed packages are checked against renv.lock", {
  lockfile <- file.path(pilot_dir, "renv.lock")
  expect_true(check_package_versions(lockfile, c("dplyr", "realtalk")))
  lock <- jsonlite::read_json(lockfile)
  lock$Packages$dplyr$Version <- "0.0.1"
  lock$Packages$realtalk$RemoteSha <- "0000000000"
  changed <- withr::local_tempfile(fileext = ".lock")
  jsonlite::write_json(lock, changed, auto_unbox = TRUE)
  expect_error(
    check_package_versions(changed, c("dplyr", "realtalk")),
    "dplyr: version .*realtalk: commit"
  )
})

# a check list written to a temporary file
check_file_fun <- function(lines, envir = parent.frame()) {
  path <- withr::local_tempfile(fileext = ".csv", .local_envir = envir)
  writeLines(lines, path)
  path
}

test_that("values outside their range, or with fractions, stop the build", {
  x <- tibble::tibble(year = 2010, month = 1, age = c(10, 80), wage = c(2, 30))
  months <- summary_table(summarise_year(x, "basic"), "months")
  bounds <- tibble::tibble(year = 2010L, wage_lower = 1, wage_upper = 50)
  ranges <- check_file_fun(c(
    "sample,variable,from_year,to_year,min,max,whole,reason",
    ",age,,,0,80,TRUE,x",
    ",wage,,,wage_lower,wage_upper,FALSE,x"
  ))
  expect_equal(check_value_ranges(months, ranges, bounds)$variables, 2)
  x$age[2] <- 81
  x$wage[1] <- 0.5
  months <- summary_table(summarise_year(x, "basic"), "months")
  expect_error(
    check_value_ranges(months, ranges, bounds),
    "at least the range's minimum:\n  basic wage.*at most the range's maximum:\n  basic age"
  )
  x$age[2] <- 40.5
  months <- summary_table(summarise_year(x, "basic"), "months")
  expect_error(check_value_ranges(months, ranges, bounds), "whole numbers:\n  basic age")
})

test_that("area codes outside Census's lists stop the build", {
  codes <- check_file_fun(c(
    "variable,statefips,code,name,source,vintages",
    "cbsafips,,10100,A,CBSA,2023",
    "countyfips,12,86,Miami-Dade,county,2023"
  ))
  extra <- check_file_fun(c("variable,statefips,code,reason", "countyfips,12,25,Dade"))
  x <- tibble::tibble(
    year = 2010,
    month = 1,
    cbsafips = c(0, 10100),
    statefips = 12,
    countyfips = c(86, 25)
  )
  s <- summarise_year(x, "basic")
  expect_equal(
    nrow(check_area_codes(summary_table(s, "variables"), summary_table(s, "pairs"), codes, extra)),
    2
  )
  # county 86 under another state, and an unknown CBSA
  x$statefips[1] <- 6
  x$cbsafips[1] <- 99999
  s <- summarise_year(x, "basic")
  expect_error(
    check_area_codes(summary_table(s, "variables"), summary_table(s, "pairs"), codes, extra),
    "basic cbsafips 99999 \\(2010; 1 year\\)\n  basic countyfips state 6 county 86"
  )
})

test_that("rule breaks stop the build unless their month is allowed", {
  rules <- tibble::tibble(
    rule = "hours_employed",
    samples = NA,
    expression = "is.na(hours) | emp == 1",
    description = ""
  )
  x <- tibble::tibble(year = 2024, month = c(1, 2), hours = c(40, 30), emp = c(1, 0))
  r <- summary_table(summarise_year(x, "basic", rules), "rules")
  none <- check_file_fun("rule,sample,from,to,reason")
  expect_error(
    check_value_rules(r, none),
    "rules across variables.*\n  basic hours_employed \\(2024; 1 month\\)"
  )
  allowed <- check_file_fun(c(
    "rule,sample,from,to,reason",
    "hours_employed,basic,2024m2,2024m2,known"
  ))
  expect_equal(check_value_rules(r, allowed)$rows_allowed, 1L)
})

test_that("year-to-year shifts are measured and the large ones warned about", {
  years <- purrr::map(
    2010:2012,
    ~ tibble::tibble(year = .x, month = 1, x = if (.x < 2012) c(1, 1, 2, 2) else c(5, 5, 5, 2))
  )
  variables <- summary_table(
    dplyr::bind_rows(purrr::map(years, ~ summarise_year(.x, "basic"))),
    "variables"
  )
  shifts <- distribution_shifts_report(variables)
  expect_equal(shifts$shift[shifts$year == 2011], 0)
  expect_equal(shifts$shift[shifts$year == 2012], 0.75)
  expect_warning(
    large <- warn_distribution_shifts(shifts),
    "1 unexpected year-to-year shifts.*basic x 2011-2012: 0.75"
  )
  expect_equal(nrow(large), 1)
})

test_that("a listed shift is marked expected and not warned about", {
  years <- purrr::map(
    2010:2012,
    ~ tibble::tibble(year = .x, month = 1, x = if (.x < 2012) c(1, 1, 2, 2) else c(5, 5, 5, 2))
  )
  variables <- summary_table(
    dplyr::bind_rows(purrr::map(years, ~ summarise_year(.x, "basic"))),
    "variables"
  )
  # a blank sample covers every sample
  expected <- check_file_fun(c("sample,variable,from_year,to_year,reason", ",x,2012,2012,new codes"))
  shifts <- mark_expected_shifts(distribution_shifts_report(variables), expected)
  expect_true(shifts$expected[shifts$year == 2012])
  expect_false(shifts$expected[shifts$year == 2011])
  expect_no_warning(large <- warn_distribution_shifts(shifts))
  expect_equal(nrow(large), 0)
})

test_that("a year is compared only with the previous year that has data", {
  # 2011 has too many distinct values to keep counts, so 2012 isn't compared
  # with 2010 across it
  years <- list(
    tibble::tibble(year = 2010, month = 1, x = c(1, 1, 2, 2)),
    tibble::tibble(year = 2011, month = 1, x = seq_len(1200)),
    tibble::tibble(year = 2012, month = 1, x = c(5, 5, 5, 2))
  )
  variables <- summary_table(
    dplyr::bind_rows(purrr::map(years, ~ summarise_year(.x, "basic"))),
    "variables"
  )
  expect_equal(nrow(dplyr::filter(distribution_shifts_report(variables), variable == "x")), 0)
})
