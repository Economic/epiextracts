# a required list for two samples, written to a temporary file
required_file_fun <- function() {
  path <- tempfile(fileext = ".csv")
  readr::write_csv(tibble::tibble(sample = c("basic", "basic", "march"), variable = c("age", "cbsafips", "age"),
                                  from_year = c(2000L, 2005L, 1962L)), path)
  path
}

# two Basic years and one March year with complete data
extracts_fun <- function() {
  basic <- tibble::tibble(year = c(2004, 2004, 2005), month = 1, age = c(30, 40, 50), cbsafips = c(NA, 1, 2))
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

test_that("a required variable absent from the extract stops the build", {
  x <- extracts_fun()
  x$march$age <- NULL
  x$march$other <- 1
  expect_error(check_required_variables(availability_fun(x), required_file_fun()), "in the extract")
})

test_that("the required list names only exported variables of its sample", {
  required <- readr::read_csv(file.path(pilot_dir, "required_variables.csv"), col_types = "cci")
  expect_false(anyDuplicated(required[c("sample", "variable")]) > 0)
  expect_true(all(required$variable %in% registry$variable[registry$export]))
})

test_that("duplicated identifiers stop the build, unique ones pass", {
  x <- tibble::tibble(year = 1979, month = 5, hrhhid = c("a", "a", "b"), pulineno = c(1, 2, 1), age = 30)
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
  labels <- tibble::tibble(variable = c("wbho", "wbho", "age"), value = c(1, 2, 80), label = c("w", "b", "80+"))
  report <- unlabelled_values_report(variables, labels)
  expect_equal(report$n_unlabelled[report$variable == "wbho"], 1L)
  expect_equal(report$unlabelled[report$variable == "wbho"], "5")
  # age labels only its top code: listed, for the categorical list to leave out
  expect_equal(report$n_unlabelled[report$variable == "age"], 3L)
})

test_that("unlabelled values stop the build unless listed", {
  x <- tibble::tibble(year = 2005, month = 3, wbho = c(1, 2, 5, NA), age = c(10, 80, 40, 3))
  variables <- summary_table(summarise_year(x, "march"), "variables")
  labels <- tibble::tibble(variable = c("wbho", "wbho", "age"), value = c(1, 2, 80), label = c("w", "b", "80+"))
  allowed_fun <- function(rows) {
    path <- withr::local_tempfile(fileext = ".csv", .local_envir = parent.frame())
    writeLines(c("sample,variable,value,reason", rows), path)
    path
  }
  # age isn't coded (any value allowed, every sample); wbho's 5 isn't listed
  expect_error(check_labelled_values(variables, labels, allowed_fun(",age,,top code only")),
               "every value has a label.*\n  march wbho 5 \\(2005; 1 year\\)")
  # listing wbho's 5 for March lets it pass; listing it for Basic doesn't
  expect_error(check_labelled_values(variables, labels, allowed_fun(c(",age,,top code only", "basic,wbho,5,x"))))
  result <- check_labelled_values(variables, labels, allowed_fun(c(",age,,top code only", "march,wbho,5,x")))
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
  expect_error(check_package_versions(changed, c("dplyr", "realtalk")), "dplyr: version .*realtalk: commit")
})
