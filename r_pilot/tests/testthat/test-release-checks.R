# The stage 3 checks on a release: the file check (C11), the regression check
# (B7) and the new-month check (B8).

# --- file check ----------------------------------------------------------------

# a tiny registry and labelled extract: what the pipeline means to write
file_check_fixture <- function(dir) {
  registry <- tibble::tibble(
    variable = c("year", "wage", "name"),
    export = TRUE,
    samples = "basic",
    label = c("Year", "Hourly wage", "Name")
  )
  value_labels <- tibble::tibble(variable = "year", value = 2025, label = "first")
  d <- tibble::tibble(year = c(2025L, 2025L), wage = c(12.5, NA), name = c("a", "bb"))
  d$year <- haven::labelled(d$year, labels = c(first = 2025L), label = "Year")
  attr(d$wage, "label") <- "Hourly wage"
  attr(d$name, "label") <- "Name"
  attr(d, "label") <- data_label("basic", unstamped_version)
  dta <- write_stata_dta(d, file.path(dir, "epi_cpsbasic_2025.dta"))
  feather <- file.path(dir, "epi_cpsbasic_2025.feather")
  arrow::write_feather(d, feather)
  list(registry = registry, value_labels = value_labels, files = c(feather, dta))
}

test_that("value-label tables read back as written", {
  dir <- withr::local_tempdir()
  f <- file_check_fixture(dir)
  expect_equal(
    read_dta_value_labels(f$files[2]),
    tibble::tibble(label_name = "year", value = 2025L, label = "first")
  )
})

test_that("stamped files holding what was meant pass the file check", {
  content <- withr::local_tempdir()
  release <- withr::local_tempdir()
  f <- file_check_fixture(content)
  notes <- tibble::tibble(
    variable = c("wage", "year"),
    note = c(1L, 1L),
    text = c("a wage note", "a year note")
  )
  label <- data_label("basic", "2026.12.10")
  out <- stamp_release_files(f$files, release, label, notes)

  expect_equal(
    nrow(release_file_problems(out[1], "basic", f$registry, f$value_labels, notes, label, content)),
    0
  )
  expect_equal(
    nrow(release_file_problems(out[2], "basic", f$registry, f$value_labels, notes, label, content)),
    0
  )
  checked <- check_release_files(out, "basic", f$registry, f$value_labels, notes, label, content)
  expect_equal(checked$files, c(1L, 1L))
})

test_that("a wrong data label, note, variable label or value label fails the file check", {
  content <- withr::local_tempdir()
  release <- withr::local_tempdir()
  f <- file_check_fixture(content)
  notes <- tibble::tibble(variable = "wage", note = 1L, text = "a wage note")
  out <- stamp_release_files(f$files, release, data_label("basic", "2026.12.10"), notes)

  # what the pipeline meant differs from what the files hold
  other_label <- data_label("basic", "2027.1.8")
  other_notes <- dplyr::mutate(notes, text = "another note")
  registry <- dplyr::mutate(f$registry, label = dplyr::if_else(variable == "wage", "Wage", label))
  value_labels <- dplyr::mutate(f$value_labels, label = "second")

  problems <- release_file_problems(
    out[2],
    "basic",
    registry,
    value_labels,
    other_notes,
    other_label,
    content
  )
  expect_setequal(problems$check, c("data label", "variable label", "value labels", "note"))
  expect_equal(problems$variable[problems$check == "note"], c("_dta note1", "wage note1"))
  expect_equal(
    release_file_problems(
      out[1],
      "basic",
      f$registry,
      f$value_labels,
      notes,
      other_label,
      content
    )$check,
    "data label"
  )
  expect_error(
    check_release_files(out, "basic", registry, value_labels, other_notes, other_label, content),
    "release files hold what the pipeline meant to write: 6 mismatches in 2 basic files"
  )
})

test_that("a column the registry doesn't expect fails the file check", {
  content <- withr::local_tempdir()
  release <- withr::local_tempdir()
  f <- file_check_fixture(content)
  out <- stamp_release_files(f$files, release, data_label("basic", "2026.12.10"))
  registry <- dplyr::filter(f$registry, variable != "name")
  problems <- release_file_problems(
    out[2],
    "basic",
    registry,
    f$value_labels,
    NULL,
    data_label("basic", "2026.12.10"),
    content
  )
  expect_equal(problems$check, "column order")
})

# --- regression check ------------------------------------------------------------

# summaries of two years of one variable, as month_summaries/variable_summaries hold them
regression_fixture <- function() {
  months <- tibble::tibble(
    sample = "basic",
    year = rep(c(2024L, 2025L), each = 2),
    variable = "age",
    month = rep(1:2, 2),
    n = 10L,
    n_missing = c(0L, 1L, 0L, 0L),
    min = 16,
    max = 80,
    mean = c(40, 41, 42, 43)
  )
  variables <- tibble::tibble(
    sample = "basic",
    year = c(2024L, 2025L),
    variable = "age",
    n_distinct = 2L,
    values = list(c(16, 80), c(16, 80)),
    counts = list(c(10L, 9L), c(12L, 8L))
  )
  list(months = months, variables = variables)
}

write_baseline <- function(fingerprints) {
  path <- withr::local_tempfile(fileext = ".csv", .local_envir = parent.frame())
  readr::write_csv(fingerprints, path, na = "")
  path
}

expected_file <- function(rows = "") {
  path <- withr::local_tempfile(fileext = ".csv", .local_envir = parent.frame())
  writeLines(c("sample,variable,from_year,to_year,reason", rows), path)
  path
}

test_that("fingerprints give each variable and year totals and hashes", {
  f <- regression_fixture()
  fp <- summary_fingerprints(f$months, f$variables, "2026.11.12")
  expect_equal(fp$rows, c(20L, 20L))
  expect_equal(fp$missing, c(1L, 0L))
  # the year's mean weights each month by its non-missing rows
  expect_equal(fp$mean, c((40 * 10 + 41 * 9) / 19, 42.5))
  expect_equal(fp$values_hash[1], fp$values_hash[2])
  expect_false(fp$counts_hash[1] == fp$counts_hash[2])
})

test_that("unchanged years pass the regression check; a change fails unless listed", {
  f <- regression_fixture()
  baseline <- write_baseline(summary_fingerprints(f$months, f$variables, "2026.11.12"))
  current <- c(basic = 2026L)

  same <- summary_fingerprints(f$months, f$variables, "2026.12.10")
  expect_equal(check_regression(same, baseline, expected_file(), current)$expected_changes, 0L)

  # 2024's March mean changes
  f$months$mean[2] <- 45
  changed <- summary_fingerprints(f$months, f$variables, "2026.12.10")
  expect_error(
    check_regression(changed, baseline, expected_file(), current),
    "basic age mean \\(2024; 1 year\\)"
  )
  listed <- expected_file("basic,age,2024,2024,a fix")
  expect_equal(check_regression(changed, baseline, listed, current)$expected_changes, 2L)
  # the current year isn't compared
  expect_no_error(check_regression(changed, baseline, expected_file(), c(basic = 2024L)))
})

test_that("hashes not kept pass the regression check whether the baseline writes them empty or NA", {
  f <- regression_fixture()
  fp <- summary_fingerprints(f$months, f$variables, "2026.11.12")
  # a variable with too many distinct values has no hashes
  fp$values_hash <- NA_character_
  fp$counts_hash <- NA_character_
  current <- c(basic = 2026L)
  for (na in c("", "NA")) {
    # accept_release() copies reports/summary_fingerprints.csv, written with "NA"
    path <- withr::local_tempfile(fileext = ".csv")
    readr::write_csv(fp, path, na = na)
    expect_equal(check_regression(fp, path, expected_file(), current)$expected_changes, 0L)
  }
})

test_that("a variable gone fails the regression check; a new one passes", {
  f <- regression_fixture()
  baseline <- write_baseline(summary_fingerprints(f$months, f$variables, "2026.11.12"))
  gone <- summary_fingerprints(
    dplyr::filter(f$months, year == 2025),
    dplyr::filter(f$variables, year == 2025),
    "2026.12.10"
  )
  expect_error(
    check_regression(gone, baseline, expected_file(), c(basic = 2026L)),
    "basic age variable no longer in the extract \\(2024"
  )
  extra <- summary_fingerprints(
    dplyr::bind_rows(f$months, dplyr::mutate(f$months, variable = "new")),
    dplyr::bind_rows(f$variables, dplyr::mutate(f$variables, variable = "new")),
    "2026.12.10"
  )
  expect_no_error(check_regression(extra, baseline, expected_file(), c(basic = 2026L)))
})

test_that("an empty baseline passes, and a blank baseline column isn't compared", {
  f <- regression_fixture()
  fp <- summary_fingerprints(f$months, f$variables, "2026.11.12")
  empty <- write_baseline(fp[0, ])
  expect_message(check_regression(fp, empty, expected_file(), c(basic = 2026L)), "No baseline yet")

  # an older baseline without value counts: a counts-only change passes
  old <- dplyr::mutate(fp, counts_hash = NA_character_)
  f$variables$counts[[1]] <- c(9L, 10L)
  changed <- summary_fingerprints(f$months, f$variables, "2026.12.10")
  expect_no_error(check_regression(changed, write_baseline(old), expected_file(), c(basic = 2026L)))
  expect_error(
    check_regression(changed, write_baseline(fp), expected_file(), c(basic = 2026L)),
    "rows per value"
  )
})

# --- new-month check ----------------------------------------------------------------

test_that("monthly labor market statistics are weighted", {
  basic <- tibble::tibble(
    month = c(1L, 1L, 1L, 1L, 2L),
    age = c(30, 40, 50, 10, 30),
    lfstat = c(1, 2, 3, 1, 1),
    basicwgt = c(1, 1, 2, 5, 1)
  )
  by_month <- split(seq_len(nrow(basic)), basic$month)
  ind <- summarise_indicators(basic, "basic", by_month, 1:2, 2026L)
  jan <- dplyr::filter(ind, month == 1)
  # the 10-year-old is left out: 4 weighted adults, 2 in the labor force
  expect_equal(jan$value[jan$indicator == "lfpr"], 0.5)
  expect_equal(jan$value[jan$indicator == "epop"], 0.25)
  expect_equal(jan$value[jan$indicator == "unemployment_rate"], 0.5)
  expect_equal(jan$n[jan$indicator == "lfpr"], 3L)

  org <- tibble::tibble(
    month = 1L,
    wage = c(10, 20, 30, NA),
    union = c(1, 0, 0, 1),
    orgwgt = c(1, 1, 3, 1)
  )
  ind <- summarise_indicators(org, "org", list(`1` = 1:4), 1L, 2026L)
  expect_equal(ind$value[ind$indicator == "median_wage"], 30)
  expect_equal(ind$value[ind$indicator == "union_rate"], 2 / 6)
  expect_equal(nrow(summarise_indicators(org, "march", list(`1` = 1:4), 1L, 2026L)), 0)
  expect_equal(weighted_median(c(3, 1, 2), c(1, 1, 1)), 2)
})

test_that("a latest month outside its band is reported and warned about", {
  # twelve months of 4% unemployment and missing shares of 0.1, then the latest
  months <- tibble::tibble(year = c(rep(2025L, 3), rep(2026L, 10)), month = c(10:12, 1:10))
  indicators <- dplyr::mutate(
    months,
    sample = "basic",
    indicator = "unemployment_rate",
    value = 0.04,
    n = 100L
  )
  month_summaries <- dplyr::mutate(
    months,
    sample = "basic",
    variable = "lfstat",
    n = 100L,
    n_missing = 10L
  )
  bands <- withr::local_tempfile(fileext = ".csv")
  writeLines(
    c(
      "measure,tolerance,unit,reason",
      "unemployment_rate,0.005,points,r",
      "missing_share,0.02,points,r"
    ),
    bands
  )
  release <- list(latest_year = 2026L, latest_month = 10L)

  report <- new_month_report(indicators, month_summaries, bands, release)
  expect_equal(nrow(report), 2)
  expect_false(any(report$outside))
  # only the previous 12 months count: 2025m10 is the 13th
  expect_equal(nrow(warn_new_month(report)), 0)

  indicators$value[nrow(indicators)] <- 0.05
  month_summaries$n_missing[nrow(month_summaries)] <- 40L
  report <- new_month_report(indicators, month_summaries, bands, release)
  expect_true(all(report$outside))
  expect_warning(warn_new_month(report), "2 statistics of 2026m10 outside their band")
})
