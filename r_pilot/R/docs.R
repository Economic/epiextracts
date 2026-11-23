# Docs metadata for the Quarto site (website/): every exported variable's
# label, group, value labels, notes and availability per sample, written as
# small CSV files the site reads. Availability is computed from the extracts
# (first/last month each variable has data), replacing the hand-typed
# columns of code/docs/variables_groups.csv.

#' The months each variable has data in one extract year: one row per
#' variable and month present in the data, with the month's row count `n`,
#' `n_missing` (empty strings count as missing) and available = any
#' non-missing value. Months absent from the data (e.g. 2025m10) have no
#' rows, so they never break a span. The missing counts also feed the
#' required-variables gate (R/validate.R).
#'
#' constant_value: the value, as text, when a variable holds one value for
#' everyone with data in the year (repeated on each of its rows that year),
#' else NA. Such a year is often a default fill where a question wasn't asked;
#' constant_values_report() lists them for review (some are legitimate, e.g.
#' universe flags).
availability_year <- function(extract, sample) {
  if (nrow(extract) == 0) return(tibble::tibble(sample = character(), year = integer(), month = integer(),
                                                variable = character(), n = integer(), n_missing = integer(),
                                                available = logical(), constant_value = character()))
  vars <- setdiff(names(extract), c("year", "month"))
  constants <- constant_values_year(extract, vars)
  extract |>
    # missing values per variable and month; check the type first: comparing
    # a numeric column with "" would convert every value to text (52 s
    # instead of 4 s for a Basic year)
    dplyr::summarise(.n = dplyr::n(),
                     dplyr::across(dplyr::all_of(vars), ~ if (is.character(.x)) sum(is.na(.x) | .x == "") else sum(is.na(.x))),
                     .by = c(year, month)) |>
    # year and month are the grouping keys: never missing in a month present
    dplyr::mutate(.year = 0L, .month = 0L) |>
    tidyr_free_longer(c(".year", ".month", vars), value = "n_missing", n = ".n") |>
    dplyr::mutate(variable = sub("^\\.", "", variable), available = n_missing < n) |>
    dplyr::mutate(sample = sample, year = as.integer(year), month = as.integer(month), .before = 1) |>
    dplyr::left_join(constants, by = "variable")
}

#' Each variable's single non-missing value in an extract year, as text (NA
#' when it takes more than one value or has no data).
constant_values_year <- function(extract, vars) {
  values <- purrr::map_chr(vars, function(v) {
    # non-missing values only (empty strings count as missing)
    x <- extract[[v]]
    x <- x[!is.na(x)]
    if (is.character(x)) x <- x[x != ""]
    if (length(x) > 0 && all(x == x[1])) as.character(x[1]) else NA_character_
  })
  tibble::tibble(variable = vars, constant_value = values)
}

#' Variables holding one value for everyone in a year, per sample: each
#' value with the years it fills (as spans), for review.
constant_values_report <- function(availability) {
  availability |>
    dplyr::filter(!is.na(constant_value), !variable %in% c("year", "month")) |>
    dplyr::distinct(sample, variable, year, constant_value) |>
    dplyr::arrange(sample, variable, year) |>
    dplyr::summarise(years = year_spans(year), n_years = dplyr::n(),
                     .by = c(sample, variable, constant_value))
}

#' Years as spans of consecutive years, e.g. "1988-1993, 1995".
year_spans <- function(years) {
  years <- sort(unique(years))
  run <- cumsum(c(1, diff(years) != 1))
  purrr::map_chr(split(years, run), ~ if (length(.x) == 1) as.character(.x) else paste(min(.x), max(.x), sep = "-")) |>
    paste(collapse = ", ")
}

#' A wide year-month table to long (variable plus a `value` column), without
#' tidyr; `n` names a column of row counts carried along as `n`, if any.
tidyr_free_longer <- function(wide, vars, value = "available", n = NULL) {
  purrr::map(vars, function(v) {
    long <- tibble::tibble(year = wide$year, month = wide$month, variable = v)
    if (!is.null(n)) long$n <- as.integer(wide[[n]])
    long[[value]] <- if (is.null(n)) wide[[v]] else as.integer(wide[[v]])
    long
  }) |>
    dplyr::bind_rows()
}

#' Availability as text, in variables_groups.csv's style: spans of
#' consecutive data months with data, joined by ", ". A span starting with
#' its year's first data month shows the year, otherwise year-m-month; one
#' ending at the sample's last data month shows "present" if that month is in
#' `latest_year` (May ended in 1981, so its spans end in a year); one covering
#' every data month is "All years". March and May show years only. "" = never.
availability_text <- function(months_with_data, available, latest_year = max(months_with_data$year)) {
  ym <- months_with_data$year * 12L + months_with_data$month - 1L
  ord <- order(ym)
  ym <- ym[ord]
  available <- available[ord]
  if (!any(available)) return("")
  if (all(available)) return("All years")
  # runs of available months over the data months, in order
  runs <- rle(available)
  ends <- cumsum(runs$lengths)
  starts <- ends - runs$lengths + 1L
  keep <- runs$values
  year_of <- ym %/% 12L
  label_start <- function(i) {
    first_of_year <- i == 1L || year_of[i - 1L] != year_of[i]
    if (first_of_year) as.character(year_of[i]) else sprintf("%dm%d", year_of[i], ym[i] %% 12L + 1L)
  }
  label_end <- function(i) {
    # the sample's last data month is "present" only if the sample still runs
    if (i == length(ym) && year_of[i] == latest_year) return("present")
    last_of_year <- i == length(ym) || year_of[i + 1L] != year_of[i]
    if (last_of_year) as.character(year_of[i]) else sprintf("%dm%d", year_of[i], ym[i] %% 12L + 1L)
  }
  purrr::map2_chr(starts[keep], ends[keep], function(s, e) {
    a <- label_start(s)
    b <- label_end(e)
    if (a == b) a else paste(a, "-", b)
  }) |>
    paste(collapse = ", ")
}

#' Availability per variable and sample, from the per-year tables. "present"
#' means the latest year of any sample (the release year).
availability_summary <- function(availability) {
  latest_year <- max(availability$year)
  availability |>
    dplyr::summarise(text = availability_text(dplyr::pick(year, month), available, latest_year),
                     .by = c(sample, variable))
}

#' One row per exported variable: label, docs group, and availability per
#' sample (basic, march, may, org), the columns variables_groups.csv had.
#' Groups come from the registry's `group` column. `overrides_file`
#' (docs_availability_overrides.csv) replaces the computed text of some
#' variable/sample cells, with a reason: blank for the earnings variables,
#' which have data in Basic though the docs point users to May and ORG, and
#' a later start where a variable is filled with a constant before its
#' question existed (March hispanic before 1971).
build_docs_variables <- function(registry, availability, overrides_file) {
  overrides <- readr::read_csv(overrides_file, col_types = readr::cols(.default = "c"), na = character())
  stopifnot(all(overrides$sample %in% c("basic", "march", "may", "org")))
  wide <- availability_summary(availability) |>
    # the overrides' text replaces the computed text
    dplyr::rows_upsert(dplyr::select(overrides, sample, variable, text), by = c("sample", "variable")) |>
    dplyr::filter(text != "") |>
    dplyr::mutate(sample = factor(sample, levels = c("basic", "march", "may", "org"))) |>
    dplyr::arrange(sample) |>
    tidyr_free_wider()
  registry |>
    dplyr::filter(export) |>
    dplyr::select(variable, label, group) |>
    dplyr::left_join(wide, by = "variable") |>
    dplyr::mutate(dplyr::across(c(basic, march, may, org), ~ dplyr::coalesce(.x, ""))) |>
    dplyr::arrange(variable)
}

#' sample/variable/text to one column per sample, without tidyr.
tidyr_free_wider <- function(long) {
  samples <- c("basic", "march", "may", "org")
  out <- tibble::tibble(variable = sort(unique(long$variable)))
  for (s in samples) {
    rows <- long[long$sample == s, ]
    out[[s]] <- rows$text[match(out$variable, rows$variable)]
  }
  out
}

#' Write the docs metadata files the site reads (format = "file" target):
#' variables.csv (label, group, availability per sample), value_labels.csv
#' (variable, value, label) and notes.csv (sample basic/march, variable,
#' note, text) for the exported variables.
write_docs_metadata <- function(variables, value_labels, notes, docs_dir) {
  fs::dir_create(docs_dir)
  files <- file.path(docs_dir, c("variables.csv", "value_labels.csv", "notes.csv"))
  readr::write_csv(variables, files[1], na = "")
  readr::write_csv(dplyr::filter(value_labels, variable %in% variables$variable), files[2], na = "")
  readr::write_csv(dplyr::filter(notes, variable %in% variables$variable), files[3], na = "")
  files
}
