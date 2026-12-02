# Per-year summaries of each extract: one pass over a year that the docs
# metadata and the validation gates (R/checks/validate.R) both read, so neither
# loads the extracts again. A year's summary reruns only when its extract
# (or the rules list) changes; a release recomputes just the latest year.

# identifiers that make a row unique in every year (unique-keys check; the
# parity check matches rows on them): personid is missing before 1998 and
# hhid before 1984, so Unicon years add Unicon's record number (missing, and
# so matching, from 1994). March has no hhid: hrhhid2 (2005-2018) and hserial
# (2001 SCHIP, 2014's two samples) make its rows unique.
join_keys <- c("year", "month", "hrhhid", "hhid", "pulineno", "unicon_recnum")
march_join_keys <- c("year", "month", "hrhhid", "hrhhid2", "hserial", "pulineno", "unicon_recnum")
sample_join_keys <- function(sample) if (sample == "march") march_join_keys else join_keys

# variables whose distinct values are kept, with their counts (labelled-values
# check, constant fills, year-to-year shifts); more than this are continuous
# amounts
max_kept_values <- 1000

# area code pairs whose combinations are kept (area-codes check): county
# codes repeat across states, so they are checked with the state
summary_pairs <- list(c("statefips", "countyfips"))

#' Summarise one extract year. Returns one row (none for an empty extract)
#' with five tables in list columns:
#' - months: per variable and month, n (rows), n_missing (empty strings
#'   count as missing), available (any value), the min, max and mean of the
#'   non-missing values and n_not_whole (values with a fraction) (numeric
#'   variables; NA for text)
#' - variables: per variable over the year, n_distinct non-missing values,
#'   the values themselves (sorted) and how many rows have each (`counts`),
#'   when there are at most max_kept_values, and constant_value (the value as
#'   text when everyone with data has the same one, often a default fill
#'   where a question wasn't asked)
#' - keys: per month, n (rows) and n_duplicate (rows whose identifiers,
#'   sample_join_keys(), repeat another row's)
#' - pairs: for each summary_pairs pair in the extract, every combination of
#'   non-missing values and its rows
#' - rules: per rule of `rules` (value_rules.csv: rule, samples, expression)
#'   that applies to the sample and whose columns are all in the extract, and
#'   per month, rows checked (expression not NA) and rows that break it
summarise_year <- function(extract, sample, rules = NULL) {
  if (nrow(extract) == 0) {
    return(tibble::tibble(
      sample = character(),
      year = integer(),
      months = list(),
      variables = list(),
      keys = list(),
      pairs = list(),
      rules = list()
    ))
  }
  year <- as.integer(extract$year[1])
  # row positions of each month, computed once for every variable
  months <- as.integer(extract$month)
  by_month <- split(seq_along(months), months)
  month_values <- as.integer(names(by_month))
  n_rows <- lengths(by_month, use.names = FALSE)
  count_by_month <- function(flag) {
    purrr::map_int(unname(by_month), ~ sum(flag[.x], na.rm = TRUE))
  }

  stats <- purrr::map(names(extract), function(v) {
    x <- extract[[v]]
    text <- is.character(x)
    missing <- if (text) is.na(x) | x == "" else is.na(x)
    # per month: min/max/mean of the values present and how many have a fraction
    month_stats <- purrr::map(by_month, function(i) {
      present <- x[i][!missing[i]]
      if (text || length(present) == 0) {
        return(c(NA_real_, NA_real_, NA_real_, NA_real_))
      }
      present <- as.double(present)
      c(
        min(present, na.rm = TRUE),
        max(present, na.rm = TRUE),
        mean(present, na.rm = TRUE),
        sum(present != round(present), na.rm = TRUE)
      )
    })
    month_stats <- unname(do.call(rbind, month_stats))
    months_tbl <- tibble::tibble(
      variable = v,
      month = month_values,
      n = n_rows,
      n_missing = count_by_month(missing),
      min = month_stats[, 1],
      max = month_stats[, 2],
      mean = month_stats[, 3],
      n_not_whole = as.integer(month_stats[, 4])
    )
    # over the year: the distinct values present and their rows
    present <- x[!missing]
    distinct <- sort(unique(present))
    kept <- length(distinct) <= max_kept_values
    variables_tbl <- tibble::tibble(
      variable = v,
      n_distinct = length(distinct),
      values = list(if (kept) distinct else NULL),
      counts = list(
        if (kept) tabulate(match(present, distinct), nbins = length(distinct)) else NULL
      ),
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
  duplicate <- if (length(key_cols) > 0) {
    vctrs::vec_duplicate_detect(extract[key_cols])
  } else {
    rep(NA, nrow(extract))
  }
  keys_tbl <- tibble::tibble(
    sample = sample,
    year = year,
    month = month_values,
    n = n_rows,
    n_duplicate = count_by_month(duplicate),
    keys = paste(key_cols, collapse = ", ")
  )

  # combinations of the area code pairs present in the extract
  pairs_tbl <- summary_pairs |>
    purrr::keep(~ all(.x %in% names(extract))) |>
    purrr::map(function(p) {
      both <- extract[!is.na(extract[[p[1]]]) & !is.na(extract[[p[2]]]), p]
      combos <- vctrs::vec_count(
        tibble::tibble(value1 = as.double(both[[1]]), value2 = as.double(both[[2]])),
        sort = "none"
      )
      tibble::tibble(
        sample = sample,
        year = year,
        variables = paste(p, collapse = ", "),
        value1 = combos$key$value1,
        value2 = combos$key$value2,
        n = combos$count
      )
    }) |>
    dplyr::bind_rows()

  # rows breaking each rule that applies here, per month
  rules_tbl <- summarise_rules(extract, sample, rules, by_month, month_values, year)

  tibble::tibble(
    sample = sample,
    year = year,
    months = list(months_tbl),
    variables = list(variables_tbl),
    keys = list(keys_tbl),
    pairs = list(pairs_tbl),
    rules = list(rules_tbl)
  )
}

#' Rows checked and rows breaking each rule, per month. A rule applies when
#' its `samples` (";"-separated, blank = every sample) include `sample` and
#' every column its expression names is in the extract.
summarise_rules <- function(extract, sample, rules, by_month, month_values, year) {
  if (is.null(rules) || nrow(rules) == 0) {
    return(tibble::tibble())
  }
  applies <- is.na(rules$samples) |
    purrr::map_lgl(strsplit(dplyr::coalesce(rules$samples, ""), ";"), ~ sample %in% .x)
  purrr::map(which(applies), function(r) {
    expression <- rlang::parse_expr(rules$expression[r])
    if (!all(all.vars(expression) %in% names(extract))) {
      return(NULL)
    }
    # TRUE = holds, FALSE = broken, NA = not checked (a column is missing)
    holds <- eval(expression, extract, baseenv())
    tibble::tibble(
      sample = sample,
      year = year,
      month = month_values,
      rule = rules$rule[r],
      n_checked = purrr::map_int(unname(by_month), ~ sum(!is.na(holds[.x]))),
      n_broken = purrr::map_int(unname(by_month), ~ sum(!holds[.x], na.rm = TRUE))
    )
  }) |>
    dplyr::bind_rows()
}

#' One of the summary tables ("months", "variables", "keys", "pairs" or
#' "rules") for every sample and year, from the combined per-year summaries.
summary_table <- function(summaries, table) {
  dplyr::bind_rows(summaries[[table]])
}
