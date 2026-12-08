# Regression check (Phase 7 stage 3, B7): every year except each sample's
# current one must summarise the same as in the previous release, apart from
# the changes listed in checks/expected_changes.csv. Compares the per-year
# summaries (R/checks/summaries.R), not the values, so it costs no extra loads.
#
# Each run writes reports/summary_fingerprints.csv: per sample, year and
# variable, readable totals (rows, missing, distinct values, min, max, mean)
# and hashes of the monthly statistics, the distinct values and their
# counts. After a release, copy it to checks/summary_baseline.csv and commit
# it: the next release is checked against it. A baseline column left blank
# (an older baseline without that summary) isn't compared.

# columns compared, with how a difference is described
fingerprint_checks <- c(
  rows = "rows",
  missing = "missing values",
  n_distinct = "number of distinct values",
  min = "minimum",
  max = "maximum",
  mean = "mean",
  months_hash = "monthly rows, missing values, min, max or mean",
  values_hash = "distinct values",
  counts_hash = "rows per value"
)

#' One row per sample, year and variable: readable totals and hashes of the
#' summaries behind them. Means are rounded to 10 significant digits, so a
#' change in summation order isn't a difference.
summary_fingerprints <- function(month_summaries, variable_summaries, version) {
  # per variable and year: totals, and a hash of the monthly statistics
  months <- month_summaries |>
    dplyr::arrange(sample, year, variable, month) |>
    # (the hash first: later lines replace min, max and mean with the year's)
    dplyr::summarise(
      months_hash = rlang::hash(list(month, n, n_missing, min, max, signif(mean, 10))),
      rows = sum(n, na.rm = TRUE),
      missing = sum(n_missing, na.rm = TRUE),
      # mean over the year's non-missing values, from the monthly means
      mean = signif(
        sum(mean * (n - n_missing), na.rm = TRUE) / sum((n - n_missing)[!is.na(mean)]),
        10
      ),
      min = suppressWarnings(min(min, na.rm = TRUE)),
      max = suppressWarnings(max(max, na.rm = TRUE)),
      .by = c(sample, year, variable)
    ) |>
    dplyr::mutate(dplyr::across(c(min, max, mean), ~ dplyr::if_else(is.finite(.x), .x, NA_real_)))

  # per variable and year: hashes of the distinct values and of their counts
  # (none when there are too many values to keep)
  values <- variable_summaries |>
    dplyr::transmute(
      sample,
      year,
      variable,
      n_distinct,
      values_hash = purrr::map_chr(
        values,
        ~ if (is.null(.x)) NA_character_ else rlang::hash(as.character(.x))
      ),
      counts_hash = if ("counts" %in% names(variable_summaries)) {
        purrr::map_chr(counts, ~ if (is.null(.x)) NA_character_ else rlang::hash(as.integer(.x)))
      } else {
        NA_character_
      }
    )

  dplyr::full_join(months, values, by = c("sample", "year", "variable")) |>
    dplyr::mutate(version = version, .before = 1) |>
    dplyr::select(version, sample, year, variable, dplyr::all_of(names(fingerprint_checks))) |>
    dplyr::arrange(sample, year, variable)
}

#' Regression check: compares `fingerprints` (summary_fingerprints()) with
#' the baseline (checks/summary_baseline.csv, the previous release's
#' fingerprints) for every year but each sample's current one
#' (`current_years`: named by sample; May has none). A difference, a variable
#' gone, or a year gone fails, unless `expected_file`
#' (checks/expected_changes.csv: sample, variable, from_year, to_year,
#' reason; blank sample = every sample, blank years = every year, variable *
#' = every variable) lists it. New variables and years pass. An empty
#' baseline (before the first release is recorded) passes with a message.
check_regression <- function(fingerprints, baseline_file, expected_file, current_years) {
  baseline <- readr::read_csv(
    baseline_file,
    col_types = readr::cols(
      year = "i",
      version = "c",
      sample = "c",
      variable = "c",
      .default = "c"
    ),
    # empty or "NA": hashes not kept (too many distinct values) are written
    # either way (accept_release() copies reports/summary_fingerprints.csv,
    # which readr writes with "NA")
    na = c("", "NA")
  )
  if (nrow(baseline) == 0) {
    message("No baseline yet (checks/summary_baseline.csv is empty): nothing compared")
    return(tibble::tibble(
      sample = character(),
      years = integer(),
      variables = integer(),
      changes = integer()
    ))
  }
  expected <- readr::read_csv(expected_file, col_types = "cciic", na = "") |>
    for_each_sample()

  # the years to compare: all but each sample's current year
  current <- tibble::tibble(sample = names(current_years), current_year = unname(current_years))
  in_scope <- function(d) {
    d |>
      dplyr::left_join(current, by = "sample") |>
      dplyr::filter(is.na(current_year) | year != current_year) |>
      dplyr::select(-current_year)
  }
  old <- in_scope(baseline)
  new <- fingerprints |>
    in_scope() |>
    dplyr::mutate(dplyr::across(dplyr::all_of(names(fingerprint_checks)), as.character))

  # each baseline variable and year, against this run's; a blank baseline
  # column isn't compared
  joined <- dplyr::left_join(
    old,
    new,
    by = c("sample", "year", "variable"),
    suffix = c("_old", "_new")
  )
  differences <- purrr::map(names(fingerprint_checks), function(col) {
    o <- joined[[paste0(col, "_old")]]
    n <- joined[[paste0(col, "_new")]]
    differs <- if (col %in% c("min", "max", "mean")) {
      # numbers compared with a little room for float storage
      on <- suppressWarnings(as.numeric(o))
      nn <- suppressWarnings(as.numeric(n))
      !is.na(on) & (is.na(nn) | abs(on - nn) > 1e-9 * pmax(1, abs(on)))
    } else {
      !is.na(o) & (is.na(n) | o != n)
    }
    tibble::tibble(
      sample = joined$sample,
      year = joined$year,
      variable = joined$variable,
      change = fingerprint_checks[[col]],
      was = o,
      now = n
    )[differs, ]
  }) |>
    dplyr::bind_rows()
  # a variable or year the baseline has and this run lacks
  gone <- joined |>
    dplyr::filter(is.na(rows_new) & is.na(n_distinct_new)) |>
    dplyr::transmute(
      sample,
      year,
      variable,
      change = "variable no longer in the extract",
      was = rows_old,
      now = NA_character_
    )
  differences <- dplyr::bind_rows(
    dplyr::filter(
      differences,
      !paste(sample, year, variable) %in% paste(gone$sample, gone$year, gone$variable)
    ),
    gone
  )

  # mark the listed changes
  listed <- purrr::pmap_lgl(
    list(differences$sample, differences$variable, differences$year),
    function(s, v, y) {
      any(
        expected$sample == s &
          (expected$variable == v | expected$variable == "*") &
          (is.na(expected$from_year) | y >= expected$from_year) &
          (is.na(expected$to_year) | y <= expected$to_year)
      )
    }
  )
  differences$expected <- listed
  # (assertr can't check an empty table: no differences pass)
  if (nrow(differences) > 0) {
    assertr::verify(
      differences,
      expected,
      description = paste0(
        "years before the current one summarise as in release ",
        paste(unique(baseline$version), collapse = ", "),
        " (or checks/expected_changes.csv lists the change)"
      ),
      error_fun = gate_error_fun(c("sample", "variable", "change"), unit = "year")
    )
  }

  dplyr::summarise(
    in_scope(dplyr::select(fingerprints, sample, year, variable)),
    years = dplyr::n_distinct(year),
    variables = dplyr::n_distinct(variable),
    .by = sample
  ) |>
    dplyr::left_join(dplyr::count(differences, sample, name = "expected_changes"), by = "sample") |>
    dplyr::mutate(expected_changes = dplyr::coalesce(expected_changes, 0L))
}
