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

availability_fun <- function(x) {
  dplyr::bind_rows(availability_year(x$basic, "basic"), availability_year(x$march, "march"))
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
