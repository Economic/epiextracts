# Accepting a release and the deploy gate (plan item 4a). Run outside
# tar_make(), by a person, once per release:
#   Rscript scripts/accept_release.R    after reviewing a finished build
#   Rscript scripts/check_release.R     before every deploy (make checkrelease)
# accept_release() records the changes the regression check was told to
# expect in checks/change_history.csv, makes this build's fingerprints the
# new baseline, empties checks/expected_changes.csv and writes
# checks/release_manifest.csv (a checksum per output file). The gate lets a
# deploy through only for files of an accepted, committed release, unless a
# reason is given to override it (recorded in the change history).

# the history's columns: one row per accepted change or deploy override
change_history_columns <- c(
  "version",
  "accepted",
  "kind",
  "sample",
  "variable",
  "from_year",
  "to_year",
  "reason"
)

#' Problems that stop a release being accepted, one row each (check,
#' detail): targets that errored in the last build, targets out of date
#' (the checks didn't run on the files there now), a build of another
#' version than config/release.yml, a fingerprint file of another version,
#' and uncommitted changes to the pipeline's code or settings. `errored` and
#' `outdated` are target names; `uncommitted` file paths (git status).
release_build_problems <- function(
  errored,
  outdated,
  built_version,
  config_version,
  fingerprint_version,
  uncommitted = character(0)
) {
  problem <- function(check, detail) tibble::tibble(check = check, detail = detail)
  dplyr::bind_rows(
    # a failed check, or a step that didn't finish
    problem("errored in the last build", errored),
    # a check that didn't see the current files, or a step not yet rebuilt
    problem("out of date: run tar_make() first", outdated),
    if (!identical(built_version, config_version)) {
      problem(
        "built for another version",
        paste0("the build is ", built_version, ", config/release.yml says ", config_version)
      )
    },
    if (!identical(fingerprint_version, config_version)) {
      problem(
        "fingerprints of another version",
        paste0("reports/summary_fingerprints.csv is ", fingerprint_version, ", not ", config_version)
      )
    },
    # the manifest records the commit; it must describe the code that built the files
    problem("uncommitted change (commit it first)", uncommitted)
  )
}

#' The warnings a person must have looked at before accepting: the new
#' month's statistics outside their band (new_month_report()) and year-to-
#' year shifts not listed in checks/expected_shifts.csv. One row each, with
#' a line of text.
unexpected_warnings <- function(new_month, shifts, threshold = shift_warning_threshold) {
  outside <- dplyr::filter(new_month, outside)
  if (!"expected" %in% names(shifts)) {
    shifts$expected <- FALSE
  }
  large <- dplyr::filter(shifts, shift >= threshold, !expected)
  dplyr::bind_rows(
    tibble::tibble(
      report = "reports/new_month.csv",
      text = paste0(
        outside$sample,
        " ",
        outside$measure,
        ifelse(is.na(outside$variable) | outside$variable == "", "", paste0(" ", outside$variable)),
        " ",
        outside$month,
        ": ",
        signif(outside$latest, 4),
        " (previous months ",
        signif(outside$previous_min, 4),
        "-",
        signif(outside$previous_max, 4),
        ")"
      )[seq_len(nrow(outside))]
    ),
    tibble::tibble(
      report = "reports/distribution_shifts.csv",
      text = paste0(
        large$sample,
        " ",
        large$variable,
        " ",
        large$previous_year,
        "-",
        large$year,
        ": shift ",
        round(large$shift, 3)
      )[seq_len(nrow(large))]
    )
  )
}

#' Read checks/change_history.csv (a header-only table when it doesn't
#' exist yet).
read_change_history <- function(history_file) {
  if (!file.exists(history_file)) {
    return(
      tibble::tibble(
        version = character(),
        accepted = character(),
        kind = character(),
        sample = character(),
        variable = character(),
        from_year = integer(),
        to_year = integer(),
        reason = character()
      )
    )
  }
  readr::read_csv(history_file, col_types = "ccccciic", na = "")
}

#' Append `rows` (sample, variable, from_year, to_year, reason) to the
#' change history as `kind`, with the version and date. Returns the rows
#' added.
append_change_history <- function(history_file, rows, version, kind, accepted = format(Sys.Date())) {
  added <- tibble::tibble(
    version = version,
    accepted = accepted,
    kind = kind,
    sample = rows$sample,
    variable = rows$variable,
    from_year = as.integer(rows$from_year),
    to_year = as.integer(rows$to_year),
    reason = rows$reason
  )[seq_len(nrow(rows)), ]
  # the whole file is rewritten, so the header is always there
  history <- dplyr::bind_rows(read_change_history(history_file), added)
  readr::write_csv(history[change_history_columns], history_file, na = "")
  added
}

#' Draft changelog lines (markdown) for one version's accepted changes.
changelog_lines <- function(history, version) {
  rows <- dplyr::filter(history, version == !!version, kind == "expected change")
  if (nrow(rows) == 0) {
    return(character(0))
  }
  years <- dplyr::case_when(
    is.na(rows$from_year) & is.na(rows$to_year) ~ "all years",
    is.na(rows$to_year) | rows$from_year == rows$to_year ~ as.character(rows$from_year),
    .default = paste0(rows$from_year, "-", rows$to_year)
  )
  paste0("- `", rows$variable, "` (", rows$sample, ", ", years, "): ", rows$reason)
}

#' A checksum per file: file (name only), bytes, md5, plus the version, the
#' git commit the files were built from and the date.
release_manifest <- function(files, version, commit, accepted = format(Sys.Date())) {
  tibble::tibble(
    version = version,
    commit = commit,
    accepted = accepted,
    file = basename(files),
    bytes = unname(file.size(files)),
    md5 = unname(tools::md5sum(files))
  ) |>
    dplyr::arrange(file)
}

#' Problems that stop a deploy, one row each (check, detail): a release not
#' accepted for the version in config/release.yml, a manifest with
#' uncommitted changes, and files to deploy that aren't in the manifest or
#' changed after acceptance.
deploy_problems <- function(manifest, files, config_version, manifest_committed = TRUE) {
  problem <- function(check, detail) tibble::tibble(check = check, detail = detail)
  if (is.null(manifest) || nrow(manifest) == 0) {
    return(problem("no release accepted", "checks/release_manifest.csv is missing: run scripts/accept_release.R"))
  }
  manifest_version <- unique(manifest$version)
  current <- tibble::tibble(file = basename(files), md5_now = unname(tools::md5sum(files)))
  joined <- dplyr::left_join(current, manifest[c("file", "md5")], by = "file")
  dplyr::bind_rows(
    if (!identical(manifest_version, config_version)) {
      problem(
        "release not accepted",
        paste0(
          "the manifest is for ",
          paste(manifest_version, collapse = ", "),
          ", config/release.yml says ",
          config_version,
          ": run scripts/accept_release.R"
        )
      )
    },
    if (!manifest_committed) {
      problem("manifest not committed", "commit checks/release_manifest.csv (accept_release.R printed the command)")
    },
    # a file the accepted build didn't write
    problem("not in the manifest", joined$file[is.na(joined$md5)]),
    # a file rewritten after acceptance, e.g. by a later partial tar_make()
    problem(
      "changed since the release was accepted",
      joined$file[!is.na(joined$md5) & joined$md5 != joined$md5_now]
    )
  )
}

#' Accept a release: refuses when `problems` (release_build_problems()) has
#' rows; otherwise records the expected changes in the change history,
#' replaces the baseline with this build's fingerprints, empties the list of
#' expected changes and writes the manifest of `output_files`. Paths are the
#' pipeline's files (scripts/accept_release.R passes them). Returns the
#' files changed and the changelog lines, for the commit message.
accept_release <- function(
  problems,
  version,
  commit,
  output_files,
  fingerprints_file = "reports/summary_fingerprints.csv",
  baseline_file = "checks/summary_baseline.csv",
  expected_file = "checks/expected_changes.csv",
  history_file = "checks/change_history.csv",
  manifest_file = "checks/release_manifest.csv",
  accepted = format(Sys.Date())
) {
  if (nrow(problems) > 0) {
    stop(
      "release ",
      version,
      " can't be accepted:\n",
      paste0("  ", problems$check, ": ", problems$detail, collapse = "\n"),
      call. = FALSE
    )
  }

  # 0. the checksums first: the slow step (reads every output file), so
  # stopping it with Ctrl-C leaves every file below as it was
  manifest <- release_manifest(output_files, version, commit, accepted)

  # 1. the changes the regression check was told to expect, kept for good
  expected <- readr::read_csv(expected_file, col_types = "cciic", na = "")
  append_change_history(history_file, expected, version, "expected change", accepted)

  # 2. this build's fingerprints become the baseline the next build is checked against
  file.copy(fingerprints_file, baseline_file, overwrite = TRUE)

  # 3. the list is relative to the old baseline: empty it, keeping the header
  readr::write_csv(expected[0, ], expected_file, na = "")

  # 4. a checksum per output file, which the deploy gate checks
  readr::write_csv(manifest, manifest_file, na = "")

  list(
    files = c(baseline_file, expected_file, history_file, manifest_file),
    changelog = changelog_lines(read_change_history(history_file), version)
  )
}

#' Files under the pipeline's control with uncommitted changes (git status),
#' for the paths given; character(0) outside a git checkout.
git_uncommitted <- function(paths) {
  status <- suppressWarnings(system2("git", c("status", "--porcelain", "--", paths), stdout = TRUE, stderr = TRUE))
  if (!is.null(attr(status, "status"))) {
    return(character(0))
  }
  files <- sub("^.. ", "", status)
  # untracked files count only where the build reads code or settings (a
  # new recode file not yet added), not e.g. scratch/
  untracked <- startsWith(status, "??")
  pipeline_code <- grepl("^(r_pilot/)?(R|targets|checks)/|^(r_pilot/)?[^/]+\\.(R|csv)$", files)
  files[!untracked | pipeline_code]
}

#' The commit the working tree is at.
git_commit <- function() {
  system2("git", c("rev-parse", "--short", "HEAD"), stdout = TRUE)
}
