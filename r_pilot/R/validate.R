# Validation gates that hold once there is no Stata output to compare with
# (Phase 7 stage 3). They read the per-year summaries (R/summaries.R), so they
# cost no extra loads of the extracts. A failed gate stops with a message
# naming what broke it (gate_error_fun()); the gate targets use
# error = "continue", so every gate reports and the rest of the build still
# finishes. check_package_versions() runs before the pipeline starts.

#' Required variables: every variable in `required_file`
#' (required_variables.csv: sample, variable, from_year) must be present and
#' never missing in every month of its sample from `from_year` on. The list
#' was drafted (2026-11-23) from the published files: each variable complete
#' in every year from that one on.
check_required_variables <- function(month_summaries, required_file) {
  required <- readr::read_csv(required_file, col_types = "cci")
  stopifnot(all(required$sample %in% c("basic", "org", "may", "march")))

  # the months each sample has data in; year and month are never missing
  months <- month_summaries |>
    dplyr::distinct(sample, year, month) |>
    assertr::assert(assertr::not_na, year, month, description = "year and month are never missing",
                    error_fun = gate_error_fun("sample"))

  # every required variable in every month from its first year, with its
  # missing count (NA when the variable isn't in the extract)
  checked <- months |>
    dplyr::inner_join(required, by = "sample", relationship = "many-to-many") |>
    dplyr::filter(year >= from_year) |>
    dplyr::left_join(dplyr::select(month_summaries, sample, year, month, variable, n, n_missing),
                     by = c("sample", "year", "month", "variable"))

  # report both failures together, then stop
  checked |>
    assertr::chain_start() |>
    assertr::verify(!is.na(n_missing), description = "required variable is in the extract") |>
    # (an absent variable fails only the check above)
    assertr::verify(is.na(n_missing) | n_missing == 0, description = "required variable is never missing") |>
    assertr::chain_end(error_fun = gate_error_fun(c("sample", "variable")))

  # what was checked, per sample
  dplyr::summarise(checked, variables = dplyr::n_distinct(variable), months = dplyr::n_distinct(year * 12L + month),
                   values = sum(n, na.rm = TRUE), .by = sample)
}

#' An assertr error_fun that stops with one line per failed check and group
#' of failing rows: the check's description, the `by` columns' values and the
#' years (as spans), e.g. "required variable is never missing: basic cbsafips
#' (2005-2007)". assertr's own error_stop prints the details but stops with
#' only "assertr stopped execution", which is all a targets log would keep.
gate_error_fun <- function(by, unit = "month") {
  function(errors, data = NULL) {
    lines <- purrr::map_chr(errors, function(e) {
      # the failing rows, grouped
      rows <- data[e$error_df$index, , drop = FALSE]
      groups <- rows |>
        dplyr::summarise(years = if ("year" %in% names(rows)) year_spans(year[!is.na(year)]) else "",
                         failures = dplyr::n(), .by = dplyr::all_of(by))
      detail <- paste0("  ", do.call(paste, groups[by]), " (", groups$years, "; ", groups$failures,
                       ifelse(groups$failures == 1, paste0(" ", unit, ")"), paste0(" ", unit, "s)")))
      paste(c(paste0(e$description, ":"), detail), collapse = "\n")
    })
    stop("Validation failed\n", paste(lines, collapse = "\n"), call. = FALSE)
  }
}

#' Unique keys: in every month, no two rows share their identifiers
#' (sample_join_keys(), the keys the parity gate matches rows on).
check_unique_keys <- function(key_summaries) {
  key_summaries |>
    assertr::verify(!is.na(n_duplicate), description = "the extract has identifier columns",
                    error_fun = gate_error_fun("sample")) |>
    assertr::verify(n_duplicate == 0, description = "rows have unique identifiers",
                    error_fun = gate_error_fun("sample"))
  dplyr::summarise(key_summaries, keys = dplyr::first(keys), months = dplyr::n(), rows = sum(n, na.rm = TRUE), .by = sample)
}

#' Labelled values: every value of a labelled variable has a label, except
#' the values in `allowed_file` (unlabelled_values_allowed.csv: sample,
#' variable, value, reason; a blank sample means every sample, a blank value
#' any value, for variables that aren't coded but label just a special value,
#' such as age's top code 80+). Catches new Census codes a recode passes
#' through, and codes a misread layout produces. A labelled variable must
#' have at most max_kept_values distinct values, or its values can't be
#' checked. Drafted from the 2026-11-25 run (reports/unlabelled_values.csv).
check_labelled_values <- function(variable_summaries, value_labels, allowed_file) {
  samples <- c("basic", "org", "may", "march")
  allowed <- readr::read_csv(allowed_file, col_types = "ccdc", na = "")
  stopifnot(all(is.na(allowed$sample) | allowed$sample %in% samples), all(!is.na(allowed$reason)))
  # a blank sample stands for each sample
  allowed <- dplyr::bind_rows(dplyr::filter(allowed, !is.na(sample)),
                              purrr::map(samples, ~ dplyr::mutate(dplyr::filter(allowed, is.na(sample)), sample = .x)))
  any_value <- dplyr::filter(allowed, is.na(value))
  listed_values <- dplyr::filter(allowed, !is.na(value))

  # labelled variables, minus those whose values aren't all coded
  labelled <- split(value_labels$value, value_labels$variable)
  checked <- variable_summaries |>
    dplyr::filter(variable %in% names(labelled)) |>
    dplyr::anti_join(any_value, by = c("sample", "variable")) |>
    assertr::verify(!purrr::map_lgl(values, is.null),
                    description = "labelled variable has few enough values to check (at most max_kept_values)",
                    error_fun = gate_error_fun(c("sample", "variable"), unit = "year"))

  # one row per unlabelled value and year, marked when the list allows it
  unlabelled <- purrr::map2(checked$values, checked$variable, ~ setdiff(as.double(.x), labelled[[.y]]))
  n <- lengths(unlabelled)
  tibble::tibble(sample = rep(checked$sample, n), variable = rep(checked$variable, n),
                 year = rep(checked$year, n), value = unlist(unlabelled, use.names = FALSE) %||% double()) |>
    dplyr::left_join(dplyr::transmute(listed_values, sample, variable, value, allowed = TRUE),
                     by = c("sample", "variable", "value")) |>
    assertr::verify(!is.na(allowed), description = "every value has a label (or is in unlabelled_values_allowed.csv)",
                    error_fun = gate_error_fun(c("sample", "variable", "value"), unit = "year"))

  # what was checked, per sample
  dplyr::summarise(checked, variables = dplyr::n_distinct(variable), years = dplyr::n_distinct(year), .by = sample)
}

#' Values without a value label, per sample, variable and year, for every
#' labelled variable whose values the summaries keep: the values and how
#' many. The labelled-values gate will apply to the categorical variables
#' only (drafted from this report); variables that label just a special
#' value, such as age's top code, are covered by value ranges instead.
unlabelled_values_report <- function(variable_summaries, value_labels) {
  labelled <- split(value_labels$value, value_labels$variable)
  variable_summaries |>
    dplyr::filter(variable %in% names(labelled), !purrr::map_lgl(values, is.null)) |>
    dplyr::mutate(unlabelled = purrr::map2(values, variable, ~ setdiff(as.double(.x), labelled[[.y]]))) |>
    dplyr::transmute(sample, variable, year, n_distinct, n_unlabelled = lengths(unlabelled),
                     unlabelled = purrr::map_chr(unlabelled, ~ paste(utils::head(.x, 20), collapse = " "))) |>
    dplyr::arrange(sample, variable, year)
}

#' Before the pipeline runs: the packages that shape the output must be the
#' versions renv.lock records (and, for GitHub packages such as realtalk, the
#' same commit), so a stray update can't change the extracts unnoticed.
#' Stops with what differs and how to fix it.
check_package_versions <- function(lockfile, packages) {
  lock <- jsonlite::read_json(lockfile)$Packages
  differs <- purrr::map_chr(packages, function(p) {
    want <- lock[[p]]
    if (is.null(want)) return(paste0(p, ": not in renv.lock"))
    have <- tryCatch(utils::packageDescription(p), warning = function(w) NULL)
    if (is.null(have) || !is.list(have)) return(paste0(p, ": not installed"))
    # GitHub packages: the commit; others: the version
    if (!is.null(want$RemoteSha) && !identical(have$RemoteSha, want$RemoteSha)) {
      return(sprintf("%s: commit %s, renv.lock has %s", p, substr(have$RemoteSha %||% "none", 1, 8), substr(want$RemoteSha, 1, 8)))
    }
    if (!identical(have$Version, want$Version)) return(sprintf("%s: version %s, renv.lock has %s", p, have$Version, want$Version))
    NA_character_
  })
  differs <- differs[!is.na(differs)]
  if (length(differs) > 0) {
    stop("Installed packages differ from renv.lock (run renv::restore() or, if the update is intended, renv::snapshot()):\n  ",
         paste(differs, collapse = "\n  "), call. = FALSE)
  }
  invisible(TRUE)
}
