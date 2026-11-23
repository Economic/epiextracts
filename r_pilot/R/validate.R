# Validation gates that hold once there is no Stata output to compare with
# (Phase 7 stage 3). They read the per-year summaries the docs step already
# computes (availability_year()), so they cost no extra loads of the extracts.
# A failed gate stops the build with a message naming what broke it
# (gate_error_fun()).

#' Required variables: every variable in `required_file`
#' (required_variables.csv: sample, variable, from_year) must be present and
#' never missing in every month of its sample from `from_year` on. The list
#' was drafted (2026-11-23) from the published files: each variable complete
#' in every year from that one on.
check_required_variables <- function(availability, required_file) {
  required <- readr::read_csv(required_file, col_types = "cci")
  stopifnot(all(required$sample %in% c("basic", "org", "may", "march")))

  # the months each sample has data in; year and month are never missing
  months <- availability |>
    dplyr::distinct(sample, year, month) |>
    assertr::assert(assertr::not_na, year, month, description = "year and month are never missing",
                    error_fun = gate_error_fun("sample"))

  # every required variable in every month from its first year, with its
  # missing count (NA when the variable isn't in the extract)
  checked <- months |>
    dplyr::inner_join(required, by = "sample", relationship = "many-to-many") |>
    dplyr::filter(year >= from_year) |>
    dplyr::left_join(dplyr::select(availability, sample, year, month, variable, n, n_missing),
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
gate_error_fun <- function(by) {
  function(errors, data = NULL) {
    lines <- purrr::map_chr(errors, function(e) {
      # the failing rows, grouped
      rows <- data[e$error_df$index, , drop = FALSE]
      groups <- rows |>
        dplyr::summarise(years = if ("year" %in% names(rows)) year_spans(year[!is.na(year)]) else "",
                         failures = dplyr::n(), .by = dplyr::all_of(by))
      detail <- paste0("  ", do.call(paste, groups[by]), " (", groups$years, "; ", groups$failures,
                       ifelse(groups$failures == 1, " month)", " months)"))
      paste(c(paste0(e$description, ":"), detail), collapse = "\n")
    })
    stop("Validation failed\n", paste(lines, collapse = "\n"), call. = FALSE)
  }
}
