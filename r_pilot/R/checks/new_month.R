# New-month check (Phase 7 stage 3, B8): the latest month's labor market
# statistics and each variable's missing share must fall within a band
# around the previous 12 months. Warns, doesn't fail: a real change in the
# economy can move a statistic outside its band. The missing share catches
# new Census codes that a recode turns into missing, and a misread layout.

#' The latest month and the 12 months before it (months the samples have),
#' compared: per Basic and ORG statistic (summarise_indicators()) and per
#' variable's missing share, the latest value and the previous months' range
#' widened by the statistic's tolerance (`bands_file`,
#' checks/new_month_bands.csv: measure, tolerance, unit, reason; unit
#' "points" adds the tolerance to the range in shares, "percent" widens it by
#' that share of the range's ends). Returns every comparison, with `outside`.
new_month_report <- function(indicator_summaries, month_summaries, bands_file, release) {
  bands <- readr::read_csv(bands_file, col_types = "cdcc", na = "")
  latest_date <- ym(release$latest_year, release$latest_month)

  # each statistic by month: the indicators, and every variable's missing share
  missing_share <- month_summaries |>
    dplyr::filter(sample %in% c("basic", "org"), n > 0) |>
    dplyr::transmute(
      sample,
      year,
      month,
      measure = "missing_share",
      variable,
      value = n_missing / n
    )
  series <- dplyr::bind_rows(
    dplyr::transmute(
      indicator_summaries,
      sample,
      year,
      month,
      measure = indicator,
      variable = "",
      value
    ),
    missing_share
  ) |>
    dplyr::mutate(date = ym(year, month)) |>
    dplyr::filter(date <= latest_date, date > latest_date - 13)

  # the latest month against the previous 12 (fewer when months are skipped)
  series |>
    dplyr::summarise(
      latest = value[date == latest_date][1],
      previous_months = sum(date < latest_date),
      previous_min = suppressWarnings(min(value[date < latest_date], na.rm = TRUE)),
      previous_max = suppressWarnings(max(value[date < latest_date], na.rm = TRUE)),
      .by = c(sample, measure, variable)
    ) |>
    dplyr::filter(!is.na(latest), previous_months > 0, is.finite(previous_min)) |>
    dplyr::left_join(bands, by = "measure") |>
    dplyr::mutate(
      low = dplyr::if_else(
        unit == "percent",
        previous_min * (1 - tolerance),
        previous_min - tolerance
      ),
      high = dplyr::if_else(
        unit == "percent",
        previous_max * (1 + tolerance),
        previous_max + tolerance
      ),
      outside = latest < low | latest > high,
      month = paste0(release$latest_year, "m", release$latest_month),
      .after = variable
    ) |>
    dplyr::select(
      sample,
      measure,
      variable,
      month,
      latest,
      previous_min,
      previous_max,
      low,
      high,
      outside
    ) |>
    dplyr::arrange(dplyr::desc(outside), sample, measure, variable)
}

#' Warn (not fail) when the latest month's statistics or missing shares fall
#' outside their bands, naming them; returns the ones outside.
warn_new_month <- function(report) {
  outside <- dplyr::filter(report, outside)
  if (nrow(outside) > 0) {
    shown <- utils::head(outside, 15)
    warning(
      nrow(outside),
      " statistics of ",
      outside$month[1],
      " outside their band around the previous 12 months (reports/new_month.csv):\n",
      paste0(
        "  ",
        shown$sample,
        " ",
        shown$measure,
        ifelse(shown$variable == "", "", paste0(" ", shown$variable)),
        ": ",
        signif(shown$latest, 4),
        " (previous months ",
        signif(shown$previous_min, 4),
        "-",
        signif(shown$previous_max, 4),
        ")",
        collapse = "\n"
      ),
      call. = FALSE
    )
  }
  outside
}
