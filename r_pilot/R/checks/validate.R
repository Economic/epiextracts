# Validation gates that hold once there is no Stata output to compare with
# (Phase 7 stage 3). They read the per-year summaries (R/checks/summaries.R), so they
# cost no extra loads of the extracts. A failed gate stops with a message
# naming what broke it (gate_error_fun()); the gate targets use
# error = "continue", so every gate reports and the rest of the build still
# finishes. check_package_versions() runs before the pipeline starts.

#' Required variables: every variable in `required_file`
#' (required_variables.csv: sample, variable, from_year, to_year, max_missing)
#' must be present and never missing in every month of its sample from
#' `from_year` through `to_year` (blank: through the latest). `max_missing`
#' (blank means 0) allows a few missing people per month, for a variable that
#' is otherwise complete; a variable can have several rows, one per span with
#' its own allowance. The list was drafted
#' (2026-11-23) from the published files: each variable complete in every
#' year from that one on.
check_required_variables <- function(month_summaries, required_file) {
  # read as text, then the number columns (to_year is optional, so it isn't
  # named in col_types: readr warns about named columns a file lacks)
  required <- readr::read_csv(required_file, col_types = readr::cols(.default = "c"))
  # an older list without the end-year column runs through the latest year
  if (!"to_year" %in% names(required)) {
    required$to_year <- NA_integer_
  }
  required <- required |>
    dplyr::mutate(dplyr::across(c(from_year, to_year, max_missing), as.integer)) |>
    # a blank allowance means none; a blank end year means no end
    dplyr::mutate(
      max_missing = dplyr::coalesce(max_missing, 0L),
      to_year = dplyr::coalesce(to_year, .Machine$integer.max)
    )
  stopifnot(all(required$sample %in% c("basic", "org", "may", "march")))

  # the months each sample has data in; year and month are never missing
  months <- month_summaries |>
    dplyr::distinct(sample, year, month) |>
    assertr::assert(
      assertr::not_na,
      year,
      month,
      description = "year and month are never missing",
      error_fun = gate_error_fun("sample")
    )

  # every required variable in every month from its first year, with its
  # missing count (NA when the variable isn't in the extract)
  checked <- months |>
    dplyr::inner_join(required, by = "sample", relationship = "many-to-many") |>
    dplyr::filter(year >= from_year, year <= to_year) |>
    dplyr::left_join(
      dplyr::select(month_summaries, sample, year, month, variable, n, n_missing),
      by = c("sample", "year", "month", "variable")
    )

  # report both failures together, then stop
  checked |>
    assertr::chain_start() |>
    assertr::verify(!is.na(n_missing), description = "required variable is in the extract") |>
    # (an absent variable fails only the check above)
    assertr::verify(
      is.na(n_missing) | n_missing <= max_missing,
      description = "required variable is never missing"
    ) |>
    assertr::chain_end(error_fun = gate_error_fun(c("sample", "variable")))

  # what was checked, per sample
  dplyr::summarise(
    checked,
    variables = dplyr::n_distinct(variable),
    months = dplyr::n_distinct(year * 12L + month),
    values = sum(n, na.rm = TRUE),
    .by = sample
  )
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
        dplyr::summarise(
          years = if ("year" %in% names(rows)) year_spans(year[!is.na(year)]) else "",
          failures = dplyr::n(),
          .by = dplyr::all_of(by)
        )
      detail <- paste0(
        "  ",
        do.call(paste, groups[by]),
        " (",
        groups$years,
        "; ",
        groups$failures,
        ifelse(groups$failures == 1, paste0(" ", unit, ")"), paste0(" ", unit, "s)"))
      )
      paste(c(paste0(e$description, ":"), detail), collapse = "\n")
    })
    stop("Validation failed\n", paste(lines, collapse = "\n"), call. = FALSE)
  }
}

#' Unique keys: in every month, no two rows share their identifiers
#' (sample_join_keys(), the keys the parity gate matches rows on).
check_unique_keys <- function(key_summaries) {
  key_summaries |>
    assertr::verify(
      !is.na(n_duplicate),
      description = "the extract has identifier columns",
      error_fun = gate_error_fun("sample")
    ) |>
    assertr::verify(
      n_duplicate == 0,
      description = "rows have unique identifiers",
      error_fun = gate_error_fun("sample")
    )
  dplyr::summarise(
    key_summaries,
    keys = dplyr::first(keys),
    months = dplyr::n(),
    rows = sum(n, na.rm = TRUE),
    .by = sample
  )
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
  allowed <- dplyr::bind_rows(
    dplyr::filter(allowed, !is.na(sample)),
    purrr::map(samples, ~ dplyr::mutate(dplyr::filter(allowed, is.na(sample)), sample = .x))
  )
  any_value <- dplyr::filter(allowed, is.na(value))
  listed_values <- dplyr::filter(allowed, !is.na(value))

  # labelled variables, minus those whose values aren't all coded
  labelled <- split(value_labels$value, value_labels$variable)
  checked <- variable_summaries |>
    dplyr::filter(variable %in% names(labelled)) |>
    dplyr::anti_join(any_value, by = c("sample", "variable")) |>
    assertr::verify(
      !purrr::map_lgl(values, is.null),
      description = "labelled variable has few enough values to check (at most max_kept_values)",
      error_fun = gate_error_fun(c("sample", "variable"), unit = "year")
    )

  # one row per unlabelled value and year, marked when the list allows it
  unlabelled <- purrr::map2(
    checked$values,
    checked$variable,
    ~ setdiff(as.double(.x), labelled[[.y]])
  )
  n <- lengths(unlabelled)
  tibble::tibble(
    sample = rep(checked$sample, n),
    variable = rep(checked$variable, n),
    year = rep(checked$year, n),
    value = unlist(unlabelled, use.names = FALSE) %||% double()
  ) |>
    dplyr::left_join(
      dplyr::transmute(listed_values, sample, variable, value, allowed = TRUE),
      by = c("sample", "variable", "value")
    ) |>
    assertr::verify(
      !is.na(allowed),
      description = "every value has a label (or is in unlabelled_values_allowed.csv)",
      error_fun = gate_error_fun(c("sample", "variable", "value"), unit = "year")
    )

  # what was checked, per sample
  dplyr::summarise(
    checked,
    variables = dplyr::n_distinct(variable),
    years = dplyr::n_distinct(year),
    .by = sample
  )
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
    dplyr::mutate(
      unlabelled = purrr::map2(values, variable, ~ setdiff(as.double(.x), labelled[[.y]]))
    ) |>
    dplyr::transmute(
      sample,
      variable,
      year,
      n_distinct,
      n_unlabelled = lengths(unlabelled),
      unlabelled = purrr::map_chr(unlabelled, ~ paste(utils::head(.x, 20), collapse = " "))
    ) |>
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
    if (is.null(want)) {
      return(paste0(p, ": not in renv.lock"))
    }
    have <- tryCatch(utils::packageDescription(p), warning = function(w) NULL)
    if (is.null(have) || !is.list(have)) {
      return(paste0(p, ": not installed"))
    }
    # GitHub packages: the commit; others: the version
    if (!is.null(want$RemoteSha) && !identical(have$RemoteSha, want$RemoteSha)) {
      return(sprintf(
        "%s: commit %s, renv.lock has %s",
        p,
        substr(have$RemoteSha %||% "none", 1, 8),
        substr(want$RemoteSha, 1, 8)
      ))
    }
    if (!identical(have$Version, want$Version)) {
      return(sprintf("%s: version %s, renv.lock has %s", p, have$Version, want$Version))
    }
    NA_character_
  })
  differs <- differs[!is.na(differs)]
  if (length(differs) > 0) {
    stop(
      "Installed packages differ from renv.lock (run renv::restore() or, if the update is intended, renv::snapshot()):\n  ",
      paste(differs, collapse = "\n  "),
      call. = FALSE
    )
  }
  invisible(TRUE)
}

# --- the checks on numbers, area codes and rules (2026-11-25) ----------------
samples_all <- c("basic", "org", "may", "march")

#' A check list's rows with a blank sample repeated for each sample.
for_each_sample <- function(rows) {
  dplyr::bind_rows(
    dplyr::filter(rows, !is.na(sample)),
    purrr::map(samples_all, ~ dplyr::mutate(dplyr::filter(rows, is.na(sample)), sample = .x))
  )
}

#' Value ranges: in every month, each listed variable's values lie within
#' its limits and, where `whole`, have no fraction. `ranges_file`
#' (checks/value_ranges.csv: sample, variable, from_year, to_year, min, max,
#' whole, reason; blank sample = every sample, blank years = all) may name
#' the year's wage limits ("wage_lower"/"wage_upper", from `wage_bounds`) as
#' limits. Catches out-of-range values a recode or a misread layout produces.
check_value_ranges <- function(month_summaries, ranges_file, wage_bounds) {
  ranges <- readr::read_csv(ranges_file, col_types = "cciiccl", col_select = 1:7, na = "") |>
    for_each_sample() |>
    dplyr::rename(low = min, high = max)
  # a limit is a number or one of the year's wage limits
  limit_fun <- function(limit, wage_lower, wage_upper) {
    dplyr::case_when(
      limit == "wage_lower" ~ wage_lower,
      limit == "wage_upper" ~ wage_upper,
      TRUE ~ suppressWarnings(as.numeric(limit))
    )
  }

  # each listed variable's months with data, with the limits for the year
  checked <- month_summaries |>
    dplyr::filter(available) |>
    dplyr::select(sample, year, month, variable, min, max, n_not_whole) |>
    dplyr::inner_join(ranges, by = c("sample", "variable"), relationship = "many-to-many") |>
    dplyr::filter(is.na(from_year) | year >= from_year, is.na(to_year) | year <= to_year) |>
    dplyr::left_join(wage_bounds, by = "year") |>
    dplyr::mutate(
      low = limit_fun(low, wage_lower, wage_upper),
      high = limit_fun(high, wage_lower, wage_upper)
    )

  # report every failure together (1e-6 for stored float precision)
  checked |>
    assertr::chain_start() |>
    assertr::verify(
      !is.na(low) & !is.na(high),
      description = "the range has limits for the year (value_ranges.csv, wage_bounds)"
    ) |>
    assertr::verify(
      is.na(low) | min >= low - 1e-6,
      description = "values are at least the range's minimum"
    ) |>
    assertr::verify(
      is.na(high) | max <= high + 1e-6,
      description = "values are at most the range's maximum"
    ) |>
    assertr::verify(!whole | n_not_whole == 0, description = "values are whole numbers") |>
    assertr::chain_end(error_fun = gate_error_fun(c("sample", "variable")))

  dplyr::summarise(
    checked,
    variables = dplyr::n_distinct(variable),
    months = dplyr::n_distinct(year * 12L + month),
    .by = sample
  )
}

#' Area codes: every non-zero cbsafips is a metro or New England area code,
#' and every state + county pair (countyfips non-zero) a county, in Census's
#' lists (checks/area_codes.csv, built by scripts/build_area_codes.R) or the
#' hand-kept extras (checks/area_codes_extra.csv: codes from older
#' definitions, with the reason). 0 means not identified.
check_area_codes <- function(variable_summaries, pair_summaries, codes_file, extra_file) {
  codes <- dplyr::bind_rows(
    readr::read_csv(codes_file, col_types = "cdd", col_select = 1:3, na = ""),
    readr::read_csv(extra_file, col_types = "cdd", col_select = 1:3, na = "")
  ) |>
    dplyr::mutate(known = TRUE) |>
    dplyr::distinct()

  # the CBSA codes present each year (a variable with too many to keep fails)
  cbsa <- dplyr::filter(variable_summaries, variable == "cbsafips", n_distinct > 0) |>
    assertr::verify(
      !purrr::map_lgl(values, is.null),
      description = "cbsafips has few enough codes to check (at most max_kept_values)",
      error_fun = gate_error_fun("sample", unit = "year")
    )
  cbsa <- tibble::tibble(
    sample = rep(cbsa$sample, lengths(cbsa$values)),
    year = rep(cbsa$year, lengths(cbsa$values)),
    variable = "cbsafips",
    statefips = NA_real_,
    code = as.double(unlist(cbsa$values, use.names = FALSE)) %||% double()
  )
  # the state and county pairs present each year
  county <- dplyr::filter(pair_summaries, variables == "statefips, countyfips") |>
    dplyr::transmute(sample, year, variable = "countyfips", statefips = value1, code = value2)

  checked <- dplyr::bind_rows(cbsa, county) |>
    dplyr::filter(code != 0) |>
    dplyr::left_join(codes, by = c("variable", "statefips", "code")) |>
    dplyr::mutate(
      known = dplyr::coalesce(known, FALSE),
      area = ifelse(is.na(statefips), code, paste0("state ", statefips, " county ", code))
    )
  assertr::verify(
    checked,
    known,
    description = "area codes are in Census's lists (checks/area_codes*.csv)",
    error_fun = gate_error_fun(c("sample", "variable", "area"), unit = "year")
  )

  dplyr::summarise(
    checked,
    codes = dplyr::n_distinct(paste(statefips, code)),
    years = dplyr::n_distinct(year),
    .by = c(sample, variable)
  )
}

#' Rules across variables: in every month, no row breaks a rule of
#' checks/value_rules.csv (counted by summarise_rules()), except in the
#' months `allowed_file` lists (checks/value_rules_allowed.csv: rule, sample,
#' from, to as e.g. 2024m1, reason).
check_value_rules <- function(rule_summaries, allowed_file) {
  to_ym <- function(x) {
    purrr::map_dbl(
      x,
      ~ {
        d <- as.numeric(strsplit(.x, "m")[[1]])
        ym(d[1], d[2])
      }
    )
  }
  allowed <- readr::read_csv(allowed_file, col_types = "ccccc") |>
    dplyr::mutate(from = to_ym(from), to = to_ym(to))

  # each month and rule, marked when an allowed window covers it
  checked <- rule_summaries |>
    dplyr::mutate(
      date = ym(year, month),
      allowed = purrr::pmap_lgl(list(rule, sample, date), function(r, s, d) {
        any(allowed$rule == r & allowed$sample == s & allowed$from <= d & allowed$to >= d)
      })
    )
  assertr::verify(
    checked,
    n_broken == 0 | allowed,
    description = "rows follow the rules across variables (checks/value_rules.csv)",
    error_fun = gate_error_fun(c("sample", "rule"))
  )

  dplyr::summarise(
    checked,
    months = dplyr::n(),
    rows_checked = sum(n_checked),
    rows_allowed = sum(n_broken[allowed]),
    .by = c(sample, rule)
  )
}

# a year-to-year shift at least this large is warned about (total variation
# distance: the share of rows that would have to change value)
shift_warning_threshold <- 0.3

#' Year-to-year shifts: for each variable whose values the summaries keep,
#' the total variation distance between one year's distribution of values
#' and the previous year's (0 = the same shares, 1 = no value in common), for
#' reports/distribution_shifts.csv. Years without data are skipped, and so
#' are the `skip` variables (identifiers, whose values change by design).
distribution_shifts_report <- function(variable_summaries, skip = c("year", "month")) {
  # every year a variable has data, whether or not its value counts were kept
  kept <- variable_summaries |>
    dplyr::filter(!variable %in% skip, n_distinct > 0) |>
    dplyr::arrange(sample, variable, year)
  has_counts <- !purrr::map_lgl(kept$counts, is.null)
  # consecutive rows of the same sample and variable, both with value counts:
  # a year without counts (too many distinct values) isn't skipped over, so a
  # year is compared only with the previous year that has data (weekpay in
  # 2025 was compared with 1988 before, the last year with few values)
  same <- which(
    kept$sample[-1] == kept$sample[-nrow(kept)] &
      kept$variable[-1] == kept$variable[-nrow(kept)] &
      has_counts[-1] &
      has_counts[-nrow(kept)]
  )
  shift <- purrr::map_dbl(same, function(i) {
    a <- kept[i, ]
    b <- kept[i + 1, ]
    values <- union(as.character(a$values[[1]]), as.character(b$values[[1]]))
    share <- function(d) {
      x <- numeric(length(values))
      x[match(as.character(d$values[[1]]), values)] <- d$counts[[1]] / sum(d$counts[[1]])
      x
    }
    sum(abs(share(a) - share(b))) / 2
  })
  tibble::tibble(
    sample = kept$sample[same + 1],
    variable = kept$variable[same + 1],
    year = kept$year[same + 1],
    previous_year = kept$year[same],
    shift = round(shift, 4)
  ) |>
    dplyr::arrange(dplyr::desc(shift))
}

#' Marks the shifts `expected_file` lists (checks/expected_shifts.csv:
#' sample, variable, from_year, to_year, reason; blank sample = every sample,
#' blank years = every year): new code lists, redesigns, universe changes,
#' dollar amounts that move with prices. Adds `expected` (TRUE/FALSE).
mark_expected_shifts <- function(shifts, expected_file) {
  expected <- readr::read_csv(expected_file, col_types = "cciic", na = "") |>
    for_each_sample()
  # a shift is expected when a listed row covers its sample, variable and year
  shifts$expected <- purrr::pmap_lgl(
    list(shifts$sample, shifts$variable, shifts$year),
    function(s, v, y) {
      any(
        expected$sample == s &
          expected$variable == v &
          (is.na(expected$from_year) | y >= expected$from_year) &
          (is.na(expected$to_year) | y <= expected$to_year)
      )
    }
  )
  shifts
}

#' Warn (not fail) about year-to-year shifts of at least `threshold` that
#' aren't marked expected (mark_expected_shifts()), naming the largest;
#' returns them.
warn_distribution_shifts <- function(shifts, threshold = shift_warning_threshold) {
  # shifts not yet marked count as unexpected
  if (!"expected" %in% names(shifts)) {
    shifts$expected <- FALSE
  }
  large <- dplyr::filter(shifts, shift >= threshold, !expected)
  if (nrow(large) > 0) {
    top <- utils::head(large, 10)
    warning(
      nrow(large),
      " unexpected year-to-year shifts of at least ",
      threshold,
      " (reports/distribution_shifts.csv; list expected ones in",
      " checks/expected_shifts.csv); largest:\n",
      paste0(
        "  ",
        top$sample,
        " ",
        top$variable,
        " ",
        top$previous_year,
        "-",
        top$year,
        ": ",
        top$shift,
        collapse = "\n"
      ),
      call. = FALSE
    )
  }
  large
}
