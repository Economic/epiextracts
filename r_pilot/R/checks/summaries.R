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
#' with six tables in list columns:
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
#' - indicators: per month, the weighted labor market statistics the
#'   new-month check follows (summarise_indicators())
summarise_year <- function(extract, sample, rules = NULL) {
  if (nrow(extract) == 0) {
    return(tibble::tibble(
      sample = character(),
      year = integer(),
      months = list(),
      variables = list(),
      keys = list(),
      pairs = list(),
      rules = list(),
      indicators = list()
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

  # weighted labor market statistics, per month
  indicators_tbl <- summarise_indicators(extract, sample, by_month, month_values, year)

  tibble::tibble(
    sample = sample,
    year = year,
    months = list(months_tbl),
    variables = list(variables_tbl),
    keys = list(keys_tbl),
    pairs = list(pairs_tbl),
    rules = list(rules_tbl),
    indicators = list(indicators_tbl)
  )
}

#' Weighted labor market statistics per month, for the new-month check
#' (check_new_month(), R/checks/new_month.R): from the Basic sample, the
#' labor force participation rate, employment-population ratio and
#' unemployment rate of people 16 and over (basicwgt); from the ORG sample,
#' the median hourly wage (wage, orgwgt) and the union rate (union, orgwgt).
#' Rates are shares (0-1). Other samples, or a sample without the columns,
#' have none. n is the unweighted rows behind each statistic.
summarise_indicators <- function(extract, sample, by_month, month_values, year) {
  # one statistic per month: value and rows used
  per_month <- function(indicator, fun) {
    stats <- purrr::map(unname(by_month), fun)
    tibble::tibble(
      sample = sample,
      year = year,
      month = month_values,
      indicator = indicator,
      value = purrr::map_dbl(stats, "value"),
      n = purrr::map_int(stats, "n")
    )
  }
  has <- function(cols) all(cols %in% names(extract))

  if (sample == "basic" && has(c("age", "lfstat", "basicwgt"))) {
    age <- extract$age
    lfstat <- extract$lfstat
    w <- extract$basicwgt
    # civilians 16+ with a labor force status and a positive weight
    adult <- !is.na(age) & age >= 16 & !is.na(lfstat) & !is.na(w) & w > 0
    share <- function(num, den) {
      function(i) {
        i <- i[den[i]]
        list(value = sum(w[i] * num[i]) / sum(w[i]), n = length(i))
      }
    }
    in_lf <- adult & lfstat %in% c(1, 2)
    return(dplyr::bind_rows(
      per_month("lfpr", share(lfstat %in% c(1, 2), adult)),
      per_month("epop", share(lfstat == 1, adult)),
      per_month("unemployment_rate", share(lfstat == 2, in_lf))
    ))
  }

  if (sample == "org" && has(c("wage", "union", "orgwgt"))) {
    w <- extract$orgwgt
    wage <- extract$wage
    union <- extract$union
    # wage earners with a positive weight
    paid <- !is.na(wage) & wage > 0 & !is.na(w) & w > 0
    covered <- !is.na(union) & !is.na(w) & w > 0
    return(dplyr::bind_rows(
      per_month("median_wage", function(i) {
        i <- i[paid[i]]
        list(value = weighted_median(wage[i], w[i]), n = length(i))
      }),
      per_month("union_rate", function(i) {
        i <- i[covered[i]]
        list(value = sum(w[i] * (union[i] == 1)) / sum(w[i]), n = length(i))
      })
    ))
  }
  tibble::tibble()
}

#' The weighted median: the smallest value whose cumulative weight reaches
#' half the total (NA without values).
weighted_median <- function(x, w) {
  if (length(x) == 0) {
    return(NA_real_)
  }
  order <- order(x)
  x <- x[order]
  share <- cumsum(w[order]) / sum(w)
  x[which(share >= 0.5)[1]]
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

#' One of the summary tables ("months", "variables", "keys", "pairs",
#' "rules" or "indicators") for every sample and year, from the combined per-year summaries.
summary_table <- function(summaries, table) {
  dplyr::bind_rows(summaries[[table]])
}
