# Per-year summaries of each extract: one pass over a year that the docs
# metadata and the validation gates (R/validate.R) both read, so neither
# loads the extracts again. A year's summary reruns only when its extract
# changes; a release recomputes just the latest year.

# variables whose distinct values are kept (labelled-values check, constant
# fills, release comparison); more than this are continuous amounts
max_kept_values <- 1000

#' Summarise one extract year. Returns one row (none for an empty extract)
#' with three tables in list columns:
#' - months: per variable and month, n (rows), n_missing (empty strings
#'   count as missing), available (any value), and the min, max and mean of
#'   the non-missing values (numeric variables; NA for text)
#' - variables: per variable over the year, n_distinct non-missing values,
#'   the values themselves (sorted, when there are at most max_kept_values)
#'   and constant_value (the value as text when everyone with data has the
#'   same one, often a default fill where a question wasn't asked)
#' - keys: per month, n (rows) and n_duplicate (rows whose identifiers,
#'   sample_join_keys(), repeat another row's)
summarise_year <- function(extract, sample) {
  if (nrow(extract) == 0) {
    return(tibble::tibble(sample = character(), year = integer(), months = list(), variables = list(), keys = list()))
  }
  year <- as.integer(extract$year[1])
  # row positions of each month, computed once for every variable
  months <- as.integer(extract$month)
  by_month <- split(seq_along(months), months)
  month_values <- as.integer(names(by_month))
  n_rows <- lengths(by_month, use.names = FALSE)

  stats <- purrr::map(names(extract), function(v) {
    x <- extract[[v]]
    text <- is.character(x)
    missing <- if (text) is.na(x) | x == "" else is.na(x)
    # per month: missing count, and min/max/mean of the values present
    month_stats <- purrr::map(by_month, function(i) {
      present <- x[i][!missing[i]]
      if (text || length(present) == 0) return(c(NA_real_, NA_real_, NA_real_))
      present <- as.double(present)
      c(min(present, na.rm = TRUE), max(present, na.rm = TRUE), mean(present, na.rm = TRUE))
    })
    month_stats <- unname(do.call(rbind, month_stats))
    months_tbl <- tibble::tibble(
      variable = v, month = month_values, n = n_rows,
      n_missing = vapply(by_month, function(i) sum(missing[i]), integer(1), USE.NAMES = FALSE),
      min = month_stats[, 1], max = month_stats[, 2], mean = month_stats[, 3]
    )
    # over the year: the distinct values present
    distinct <- sort(unique(x[!missing]))
    variables_tbl <- tibble::tibble(
      variable = v, n_distinct = length(distinct),
      values = list(if (length(distinct) <= max_kept_values) distinct else NULL),
      constant_value = if (length(distinct) == 1) as.character(distinct) else NA_character_
    )
    list(months = months_tbl, variables = variables_tbl)
  })

  months_tbl <- dplyr::bind_rows(purrr::map(stats, "months")) |>
    dplyr::mutate(available = n_missing < n, .after = n_missing) |>
    dplyr::mutate(sample = sample, year = year, .before = 1)
  variables_tbl <- dplyr::bind_rows(purrr::map(stats, "variables")) |>
    dplyr::mutate(sample = sample, year = year, .before = 1)

  # rows whose identifiers repeat another row's, per month
  key_cols <- intersect(sample_join_keys(sample), names(extract))
  duplicate <- if (length(key_cols) > 0) vctrs::vec_duplicate_detect(extract[key_cols]) else rep(NA, nrow(extract))
  keys_tbl <- tibble::tibble(sample = sample, year = year, month = month_values, n = n_rows,
                             n_duplicate = vapply(by_month, function(i) sum(duplicate[i]), integer(1), USE.NAMES = FALSE),
                             keys = paste(key_cols, collapse = ", "))

  tibble::tibble(sample = sample, year = year, months = list(months_tbl),
                 variables = list(variables_tbl), keys = list(keys_tbl))
}

#' One of the summary tables ("months", "variables" or "keys") for every
#' sample and year, from the combined per-year summaries.
summary_table <- function(summaries, table) {
  dplyr::bind_rows(summaries[[table]])
}
