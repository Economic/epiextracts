test_that("wages outside the limits both pipelines share are excepted, others still compared", {
  registry <- tibble::tibble(
    variable = c("year", "month", "id", "wage"),
    tolerance = c(0, 0, 0, 0.01)
  )
  r <- tibble::tibble(year = 2025L, month = 1L, id = 1:4, wage = c(10, 240, NA, 20))
  # Stata: 240 kept under its higher limit; R trimmed 245 that Stata kept; 20 vs 21 a real mismatch
  s <- tibble::tibble(year = 2025L, month = 1L, id = 1:4, wage = c(10, NA, 245, 21))
  read_side <- function(d) function(cols) d[cols]
  bounds <- tibble::tibble(year = 2025L, lower = 1.26, upper = 234.82)
  # a copy of compare_values() that sees this toy table's columns and keys
  cv <- compare_values
  environment(cv) <- list2env(
    list(
      export_columns = function(...) c("year", "month", "id", "wage"),
      sample_join_keys = function(...) c("year", "month", "id")
    ),
    parent = environment(compare_values)
  )
  report <- cv(
    read_side(r),
    read_side(s),
    names(s),
    registry,
    "basic",
    tibble::tibble(variable = character(), sample = character(), from = numeric(), to = numeric()),
    wage_bounds = bounds
  )
  expect_equal(report$n_excepted, 2)
  expect_equal(report$n_value_mismatch, 1)
  expect_equal(report$n_missingness_mismatch, 0)
})

test_that("rows in only one file are excepted only inside a (rows) window", {
  registry <- tibble::tibble(variable = c("year", "month", "id", "x"), tolerance = 0)
  # Stata has two rows R lacks: id 2 in January (excepted), id 4 in February
  r <- tibble::tibble(year = 1995L, month = c(1L, 2L), id = c(1L, 3L), x = 1)
  s <- tibble::tibble(year = 1995L, month = c(1L, 1L, 2L, 2L), id = 1:4, x = 1)
  read_side <- function(d) function(cols) d[cols]
  cv <- compare_values
  environment(cv) <- list2env(
    list(
      export_columns = function(...) c("year", "month", "id", "x"),
      sample_join_keys = function(...) c("year", "month", "id")
    ),
    parent = environment(compare_values)
  )
  exceptions <- tibble::tibble(variable = "(rows)", sample = "org", from = ym(1995, 1), to = ym(1995, 1))
  report <- cv(read_side(r), read_side(s), names(s), registry, "org", exceptions)
  expect_equal(report$n_only_stata, 1)
  expect_equal(report$n_only_excepted, 1)
  # another sample's window excepts nothing
  report <- cv(read_side(r), read_side(s), names(s), registry, "basic", exceptions)
  expect_equal(report$n_only_stata, 2)
})

test_that("listed metadata changes don't fail the gate, others still do", {
  values <- tibble::tibble(
    sample = "basic",
    year = 2024L,
    variable = "age",
    in_reference = TRUE,
    n_only_r = 0,
    n_only_stata = 0,
    n_missingness_mismatch = 0,
    n_value_mismatch = 0,
    n_not_whole = 0,
    n_compared = 10,
    n_excepted_mismatch = 0
  )
  metadata <- tibble::tibble(
    sample = "basic",
    year = 2024L,
    check = "value labels",
    variable = c("ind17", "ind22"),
    published = "a",
    r = "b",
    ok = FALSE
  )
  # a blank sample in the file stands for every sample
  path <- withr::local_tempfile(fileext = ".csv")
  writeLines(c("sample,variable,check,reason", ",ind17,value labels,corrected"), path)
  exceptions <- read_parity_metadata_exceptions(path)
  expect_setequal(exceptions$sample, c("basic", "org", "may", "march"))
  expect_error(parity_gate(values, metadata, exceptions), "ind22")
  expect_no_error(parity_gate(values, metadata[1, ], exceptions))
})

test_that("a column R adds fails the gate unless listed as a new column", {
  # as compare_values_year() reports a column the published file lacks
  values <- tibble::tibble(
    sample = "basic",
    year = 2024L,
    variable = "indcode",
    in_reference = FALSE,
    n_only_r = 0,
    n_only_stata = 0,
    n_missingness_mismatch = NA_real_,
    n_value_mismatch = NA_real_,
    n_not_whole = NA_real_,
    n_compared = NA_real_,
    n_excepted_mismatch = NA_real_
  )
  metadata <- tibble::tibble(
    sample = "basic",
    year = 2024L,
    check = "data label",
    variable = "(dataset)",
    published = "a",
    r = "a",
    ok = TRUE
  )
  path <- withr::local_tempfile(fileext = ".csv")
  writeLines(c("sample,variable,check,reason", "org,indcode,new column,added"), path)
  expect_error(parity_gate(values, metadata, read_parity_metadata_exceptions(path)), "indcode")
  writeLines(c("sample,variable,check,reason", "basic,indcode,new column,added"), path)
  expect_no_error(parity_gate(values, metadata, read_parity_metadata_exceptions(path)))
})

test_that("file names follow write_extract(): annual, monthly for a partial year, none for ORG before 1979", {
  full <- list(year = 2024L, months = 1:12, partial = FALSE)
  partial <- list(year = 2026L, months = 1:2, partial = TRUE)
  expect_equal(extract_file_names(full, "basic", "feather"), "epi_cpsbasic_2024.feather")
  expect_equal(
    extract_file_names(partial, "org", "dta"),
    c("epi_cpsorg_2026_1.dta", "epi_cpsorg_2026_2.dta")
  )
  expect_length(
    extract_file_names(list(year = 1978L, months = 1:12, partial = FALSE), "org", "dta"),
    0
  )
  # the parity check stops when the main pipeline hasn't written a file yet
  expect_error(content_file_paths(full, "basic", withr::local_tempdir()), "not built yet")
})

# --- what a release's parity check compares (scripts/check_parity.R) --------

parity_sample_years <- list(basic = 1976:2026, org = 1979:2026, may = 1973:1981, march = 1962:2026)
parity_release <- list(latest_year = 2026L, latest_month = 10L)
expected_rows <- function(...) {
  tibble::tibble(...) |>
    dplyr::mutate(reason = "test") |>
    for_each_sample()
}
no_expected <- expected_rows(sample = character(), variable = character(), from_year = integer(), to_year = integer())

test_that("a release's check compares the latest Basic, ORG and March years", {
  files <- parity_check_files(parity_release, 2026L, no_expected, parity_sample_years)
  expect_equal(files$sample, c("basic", "org", "march"))
  expect_equal(files$year, c(2026L, 2026L, 2026L))
  expect_true(all(files$why == "latest"))
})

test_that("years with an intended change, and years asked for, are compared too", {
  expected <- expected_rows(
    sample = c("basic", "march"),
    variable = c("wage", "veteran"),
    from_year = c(1990L, 1963L),
    to_year = c(1991L, 1963L)
  )
  files <- parity_check_files(
    parity_release,
    2026L,
    expected,
    parity_sample_years,
    extra = tibble::tibble(sample = "may", year = 1975L)
  )
  expect_equal(paste(files$sample, files$year), c("basic 1990", "basic 1991", "basic 2026", "org 2026", "may 1975", "march 1963", "march 2026"))
  expect_equal(files$why[files$sample == "may"], "asked")

  # blank sample: every sample, in its own years; blank end year: through the latest
  expected <- expected_rows(sample = NA_character_, variable = "x", from_year = 2025L, to_year = NA_integer_)
  files <- parity_check_files(parity_release, 2026L, expected, parity_sample_years)
  expect_equal(paste(files$sample, files$year), c("basic 2025", "basic 2026", "org 2025", "org 2026", "march 2025", "march 2026"))
  # a year that's both latest and listed is compared once, with both reasons
  expect_equal(files$why[files$sample == "basic" & files$year == 2026L], "latest, expected change")
  # ORG has no years before 1979
  expected <- expected_rows(sample = "org", variable = "x", from_year = 1976L, to_year = 1979L)
  files <- parity_check_files(parity_release, 2026L, expected, parity_sample_years)
  expect_equal(files$year[files$sample == "org"], c(1979L, 2026L))
})

test_that("Stata code changes come from the checkout, new files and master", {
  calls <- list()
  fake_git <- function(args) {
    calls[[length(calls) + 1]] <<- args
    switch(
      args[1],
      diff = "code/variables/generate_age.do",
      `ls-files` = "code/variables/generate_new.do",
      log = c("master: 1a2b3c fix wage", "master: 1a2b3c fix wage")
    )
  }
  expect_equal(
    stata_code_changes("abc1234", run_git = fake_git),
    c("code/variables/generate_age.do", "code/variables/generate_new.do", "master: 1a2b3c fix wage")
  )
  # master's commits since the release, only in the Stata folders
  expect_true(any(purrr::map_lgl(calls, ~ "abc1234..master" %in% .x && "code/ado" %in% .x)))
  # nothing changed
  expect_length(stata_code_changes("abc1234", run_git = function(args) character(0)), 0)
})
