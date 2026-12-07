# Accepting a release and the deploy gate (R/release/accept.R), on small
# temporary files: no build or targets store needed

# a temporary pipeline folder with the files accept_release() touches
release_fixture <- function(expected_rows = TRUE) {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  fs::dir_create(file.path(dir, c("checks", "reports", "output")))
  readr::write_csv(
    tibble::tibble(version = "2026.12.10", sample = "basic", year = 2020L, variable = "age", rows = 10L),
    file.path(dir, "reports/summary_fingerprints.csv")
  )
  readr::write_csv(
    tibble::tibble(version = "old", sample = "basic", year = 2020L, variable = "age", rows = 9L),
    file.path(dir, "checks/summary_baseline.csv")
  )
  expected <- tibble::tibble(
    sample = "march",
    variable = "veteran",
    from_year = 1963L,
    to_year = 1963L,
    reason = "Code 7 recoded as non-veteran"
  )
  readr::write_csv(if (expected_rows) expected else expected[0, ], file.path(dir, "checks/expected_changes.csv"), na = "")
  writeLines("a", file.path(dir, "output/epi_cpsbasic_2020.dta"))
  writeLines("b", file.path(dir, "output/epi_cpsbasic_2020.feather"))
  dir
}

no_problems <- release_build_problems(character(0), character(0), "v1", "v1", "v1")

accept_in <- function(dir, version = "2026.12.10", problems = no_problems) {
  accept_release(
    problems,
    version,
    "abc1234",
    list.files(file.path(dir, "output"), full.names = TRUE),
    fingerprints_file = file.path(dir, "reports/summary_fingerprints.csv"),
    baseline_file = file.path(dir, "checks/summary_baseline.csv"),
    expected_file = file.path(dir, "checks/expected_changes.csv"),
    history_file = file.path(dir, "checks/change_history.csv"),
    manifest_file = file.path(dir, "checks/release_manifest.csv"),
    accepted = "2026-12-11"
  )
}

test_that("a release with an error, stale targets or another version can't be accepted", {
  expect_equal(nrow(no_problems), 0)
  problems <- release_build_problems(
    errored = "validate_regression",
    outdated = c("basic_dta", "org_dta"),
    built_version = "2026.11.12",
    config_version = "2026.12.10",
    fingerprint_version = "2026.11.12",
    uncommitted = "r_pilot/variables.csv"
  )
  expect_setequal(
    unique(problems$check),
    c(
      "errored in the last build",
      "out of date: run tar_make() first",
      "built for another version",
      "fingerprints of another version",
      "uncommitted change (commit it first)"
    )
  )
  expect_equal(sum(problems$check == "out of date: run tar_make() first"), 2)

  # and accept_release() refuses, changing nothing
  dir <- release_fixture()
  expect_error(accept_in(dir, problems = problems), "can't be accepted")
  expect_false(file.exists(file.path(dir, "checks/release_manifest.csv")))
  expect_equal(nrow(readr::read_csv(file.path(dir, "checks/expected_changes.csv"), show_col_types = FALSE)), 1)
})

test_that("accepting records the expected changes, resets the baseline and writes the manifest", {
  dir <- release_fixture()
  result <- accept_in(dir)

  # the expected change is kept in the history, with version and date
  history <- read_change_history(file.path(dir, "checks/change_history.csv"))
  expect_equal(history$version, "2026.12.10")
  expect_equal(history$accepted, "2026-12-11")
  expect_equal(history$kind, "expected change")
  expect_equal(history$variable, "veteran")

  # the baseline is this build's fingerprints; the list of expected changes is empty, header kept
  expect_equal(
    readLines(file.path(dir, "checks/summary_baseline.csv")),
    readLines(file.path(dir, "reports/summary_fingerprints.csv"))
  )
  expect_equal(
    readLines(file.path(dir, "checks/expected_changes.csv")),
    "sample,variable,from_year,to_year,reason"
  )

  # one checksum per output file
  manifest <- readr::read_csv(file.path(dir, "checks/release_manifest.csv"), show_col_types = FALSE)
  expect_equal(manifest$file, c("epi_cpsbasic_2020.dta", "epi_cpsbasic_2020.feather"))
  expect_equal(unique(manifest$commit), "abc1234")

  # the draft changelog line
  expect_equal(result$changelog, "- `veteran` (march, 1963): Code 7 recoded as non-veteran")

  # a second release adds to the history rather than replacing it
  readr::write_csv(
    tibble::tibble(sample = "basic", variable = "wage", from_year = 2023L, to_year = 2024L, reason = "Top codes"),
    file.path(dir, "checks/expected_changes.csv")
  )
  result <- accept_in(dir, version = "2027.1.14")
  history <- read_change_history(file.path(dir, "checks/change_history.csv"))
  expect_equal(history$version, c("2026.12.10", "2027.1.14"))
  expect_equal(result$changelog, "- `wage` (basic, 2023-2024): Top codes")
})

test_that("accepting with no expected changes still writes the history file", {
  dir <- release_fixture(expected_rows = FALSE)
  result <- accept_in(dir)
  expect_equal(
    readLines(file.path(dir, "checks/change_history.csv")),
    paste(change_history_columns, collapse = ",")
  )
  expect_length(result$changelog, 0)
})

test_that("the gate passes the accepted files and stops changed or unknown ones", {
  dir <- release_fixture()
  accept_in(dir)
  manifest <- readr::read_csv(file.path(dir, "checks/release_manifest.csv"), show_col_types = FALSE)
  files <- list.files(file.path(dir, "output"), full.names = TRUE)
  expect_equal(nrow(deploy_problems(manifest, files, "2026.12.10")), 0)

  # another version in config/release.yml: not accepted yet
  expect_equal(deploy_problems(manifest, files, "2027.1.14")$check, "release not accepted")
  # the manifest not committed
  expect_equal(deploy_problems(manifest, files, "2026.12.10", manifest_committed = FALSE)$check, "manifest not committed")
  # a file rewritten after acceptance, and one the accepted build didn't write
  writeLines("changed", files[1])
  writeLines("new", file.path(dir, "output/epi_cpsorg_2020.dta"))
  problems <- deploy_problems(manifest, list.files(file.path(dir, "output"), full.names = TRUE), "2026.12.10")
  expect_equal(
    problems$detail[problems$check == "changed since the release was accepted"],
    "epi_cpsbasic_2020.dta"
  )
  expect_equal(problems$detail[problems$check == "not in the manifest"], "epi_cpsorg_2020.dta")
  # no manifest at all
  expect_equal(deploy_problems(NULL, files, "2026.12.10")$check, "no release accepted")
})

test_that("a deploy override is recorded with its reason", {
  dir <- withr::local_tempdir()
  history_file <- file.path(dir, "change_history.csv")
  append_change_history(
    history_file,
    tibble::tibble(
      sample = NA_character_,
      variable = NA_character_,
      from_year = NA_integer_,
      to_year = NA_integer_,
      reason = "Hotfix [gate: release not accepted]"
    ),
    "2026.12.10",
    "deploy override",
    accepted = "2026-12-12"
  )
  history <- read_change_history(history_file)
  expect_equal(history$kind, "deploy override")
  expect_equal(history$reason, "Hotfix [gate: release not accepted]")
  # overrides aren't changelog lines
  expect_length(changelog_lines(history, "2026.12.10"), 0)
})

test_that("unexpected warnings list out-of-band statistics and unlisted shifts", {
  new_month <- tibble::tibble(
    sample = "basic",
    measure = c("epop", "missing share"),
    variable = c("", "wage"),
    month = "2026m10",
    latest = c(0.6, 0.2),
    previous_min = c(0.59, 0.1),
    previous_max = c(0.61, 0.12),
    outside = c(FALSE, TRUE)
  )
  shifts <- tibble::tibble(
    sample = "basic",
    variable = c("indcode", "veteran", "age"),
    year = 2020L,
    previous_year = 2019L,
    shift = c(1, 0.5, 0.01),
    expected = c(TRUE, FALSE, FALSE)
  )
  warnings <- unexpected_warnings(new_month, shifts)
  expect_equal(nrow(warnings), 2)
  expect_match(warnings$text[1], "missing share wage 2026m10")
  expect_match(warnings$text[2], "veteran 2019-2020")
  # none at all
  expect_equal(nrow(unexpected_warnings(new_month[1, ], shifts[1, ])), 0)
})
