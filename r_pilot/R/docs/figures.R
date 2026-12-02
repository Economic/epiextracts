# Data behind the variable-page figures (website/R/figures/), computed from
# the extracts one year at a time (replaces the data steps of
# code/docs/analysis/*_analysis.do and website/R/figure_data.R). Each year's
# branch summarises every figure that uses that sample-year; one final step
# keeps complete years, adjusts dollars for inflation and writes one CSV per
# figure to website/data/figures/.

# ---- summary helpers ----------------------------------------------------------

#' Weighted mean over rows where both value and weight are present
#' (Stata's gcollapse (mean) [pw=]).
wmean <- function(x, w) {
  keep <- !is.na(x) & !is.na(w)
  sum(x[keep] * w[keep]) / sum(w[keep])
}

#' Weighted median as Stata's (p50) [pw=] computes it: the first value whose
#' cumulative weight passes half the total, averaged with the next value when
#' it lands exactly on half.
weighted_median <- function(x, w) {
  keep <- !is.na(x) & !is.na(w)
  x <- x[keep]
  w <- w[keep]
  o <- order(x)
  x <- x[o]
  cum_w <- cumsum(w[o])
  half <- sum(w) / 2
  i <- which(cum_w >= half)[1]
  if (isTRUE(all.equal(cum_w[i], half))) (x[i] + x[i + 1]) / 2 else x[i]
}

#' Percent of rows in each category of `var` (rows with `var` missing left
#' out), weighted, one row per year and category.
category_shares <- function(d, var) {
  d |>
    dplyr::filter(!is.na({{ var }})) |>
    dplyr::mutate(category = {{ var }}) |>
    dplyr::summarise(wgt = sum(wgt, na.rm = TRUE), .by = c(year, category)) |>
    dplyr::mutate(share = 100 * wgt / sum(wgt, na.rm = TRUE), .by = year, .keep = "unused")
}

#' Weighted percent with `var` == 1 among employed 16-64 year olds, by gender
#' (the self-employment and public sector figures).
employed_share_by_gender <- function(d, var) {
  d |>
    dplyr::filter(!is.na({{ var }}), age >= 16, age <= 64, emp == 1) |>
    dplyr::summarise(share = 100 * wmean({{ var }}, wgt), .by = c(year, female))
}

#' Weighted percent with `var` == 1 among 16-64 year olds, by gender (the
#' earnings-sample figures).
share_by_gender <- function(d, var) {
  d |>
    dplyr::filter(!is.na({{ var }}), age >= 16, age <= 64) |>
    dplyr::summarise(share = 100 * wmean({{ var }}, wgt), .by = c(year, female))
}

#' Dollar columns in end-year dollars, with the pipeline's price index (R/wages/cpi.R).
deflate <- function(d, cols, cpi, end_year) {
  base <- cpi$price_index[cpi$year == end_year]
  d |>
    dplyr::left_join(cpi, by = "year") |>
    dplyr::mutate(dplyr::across({{ cols }}, ~ .x * base / price_index)) |>
    dplyr::select(-price_index)
}

# ---- one spec per figure --------------------------------------------------------
# sources: per sample, the years used (first, last; Inf = through the end
#          year) and the weight, copied into a `wgt` column
# cols:    columns the summary needs besides year and the weight
# summary: collapses one sample-year to a few rows
# latest:  TRUE for figures of the end year alone (bar charts, maps)
# finish:  optional step on the combined table, given cpi and end_year
may_basic <- list(
  may = list(years = c(1973, 1975), wgt = "basicwgt"),
  basic = list(years = c(1976, Inf), wgt = "basicwgt")
)
may_org <- list(
  may = list(years = c(1973, 1978), wgt = "basicwgt"),
  org = list(years = c(1979, Inf), wgt = "orgwgt")
)
may_org_union <- list(
  may = list(years = c(1973, 1981), wgt = "basicwgt"),
  org = list(years = c(1983, Inf), wgt = "orgwgt")
)
basic_only <- list(basic = list(years = c(1976, Inf), wgt = "basicwgt"))
org_only <- list(org = list(years = c(1979, Inf), wgt = "orgwgt"))

figure_specs <- list(
  # share of the civilian population by age group; ages 0+ consistent from 1982
  age = list(
    sources = list(basic = list(years = c(1982, Inf), wgt = "finalwgt")),
    cols = "age",
    summary = function(d) {
      d |>
        dplyr::mutate(
          age_group = cut(
            age,
            breaks = c(0, 15, 24, 39, 54, 64, 80),
            labels = c(
              "Ages 0-15",
              "Ages 16-24",
              "Ages 25-39",
              "Ages 40-54",
              "Ages 55-64",
              "Ages 65+"
            ),
            include.lowest = TRUE
          )
        ) |>
        dplyr::summarise(wgt = sum(wgt, na.rm = TRUE), .by = c(year, age_group)) |>
        dplyr::mutate(share = 100 * wgt / sum(wgt, na.rm = TRUE), .by = year, .keep = "unused")
    }
  ),

  # prime-age (25-54) labor force participation by gender; in labor force = employed or unemployed
  lfstat = list(
    sources = basic_only,
    cols = c("age", "female", "lfstat"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 25, age <= 54, !is.na(lfstat)) |>
        dplyr::summarise(lfpr = 100 * wmean(lfstat %in% c(1, 2), wgt), .by = c(year, female))
    }
  ),

  # prime-age (25-54) share not in the labor force, by gender
  nilf = list(
    sources = basic_only,
    cols = c("age", "female", "nilf"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 25, age <= 54) |>
        dplyr::summarise(share = 100 * wmean(nilf, wgt), .by = c(year, female))
    }
  ),

  # unemployment rates, Black and non-Black workers (labor force = employed or unemployed)
  unemp = list(
    sources = basic_only,
    cols = c("unemp", "emp", "wbho"),
    summary = function(d) {
      d |>
        dplyr::filter(unemp == 1 | emp == 1, !is.na(wbho)) |>
        dplyr::mutate(group = dplyr::if_else(wbho == 2, "black", "nonblack")) |>
        dplyr::summarise(rate = 100 * wmean(unemp, wgt), .by = c(year, group))
    }
  ),

  # educational attainment shares, ages 25+
  educ = list(
    sources = may_basic,
    cols = c("age", "educ"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 25, !is.na(educ)) |>
        dplyr::summarise(
          dplyr::across(
            educ,
            list(
              lths = ~ 100 * wmean(.x == 1, wgt),
              hs = ~ 100 * wmean(.x == 2, wgt),
              some = ~ 100 * wmean(.x == 3, wgt),
              college = ~ 100 * wmean(.x == 4, wgt),
              advanced = ~ 100 * wmean(.x == 5, wgt)
            ),
            .names = "{.fn}"
          ),
          .by = year
        )
    }
  ),

  # school enrollment by age group, from 1984
  schenrl = list(
    sources = list(basic = list(years = c(1984, Inf), wgt = "basicwgt")),
    cols = c("age", "schenrl"),
    summary = function(d) {
      d |>
        dplyr::mutate(
          age_group = cut(
            age,
            breaks = c(15, 21, 24, 39, 54),
            labels = c("Ages 16-21", "Ages 22-24", "Ages 25-39", "Ages 40-54")
          )
        ) |>
        dplyr::filter(!is.na(age_group)) |>
        dplyr::summarise(share = 100 * wmean(schenrl, wgt), .by = c(year, age_group))
    }
  ),

  # employment-to-population ratios, overall and prime-age (25-54); 1976+ annual data
  emp = list(
    sources = basic_only,
    cols = c("age", "emp"),
    summary = function(d) {
      d |>
        dplyr::filter(!is.na(emp)) |>
        dplyr::summarise(
          allepop = 100 * wmean(emp == 1, wgt),
          primeepop = 100 * wmean(dplyr::if_else(age >= 25 & age <= 54, emp == 1, NA), wgt),
          .by = year
        )
    }
  ),

  # veteran status of men ages 18+
  veteran = list(
    sources = may_basic,
    cols = c("age", "female", "veteran"),
    summary = function(d) {
      d |>
        dplyr::filter(!is.na(veteran), age >= 18, female == 0) |>
        dplyr::summarise(share = 100 * wmean(veteran, wgt), .by = year)
    }
  ),

  # multiple jobholders among workers ages 16+, by gender
  multjobs = list(
    sources = basic_only,
    cols = c("age", "female", "multjobs"),
    summary = function(d) {
      d |>
        dplyr::filter(!is.na(multjobs), age >= 16) |>
        dplyr::summarise(share = 100 * wmean(multjobs, wgt), .by = c(year, female))
    }
  ),

  # part-time for economic reasons as a share of the employed (16+), by race/ethnicity
  ptecon = list(
    sources = may_basic,
    cols = c("age", "ptecon", "lfstat", "wbho"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 16, !is.na(ptecon), lfstat == 1, !is.na(wbho)) |>
        dplyr::summarise(share = 100 * wmean(ptecon == 1, wgt), .by = c(year, wbho))
    }
  ),

  # self-employment and public sector shares of employed workers 16-64, by gender
  selfemp = list(
    sources = may_basic,
    cols = c("age", "emp", "female", "selfemp"),
    summary = function(d) employed_share_by_gender(d, selfemp)
  ),
  selfinc = list(
    sources = may_basic,
    cols = c("age", "emp", "female", "selfinc"),
    summary = function(d) employed_share_by_gender(d, selfinc)
  ),
  pubsec = list(
    sources = may_basic,
    cols = c("age", "emp", "female", "pubsec"),
    summary = function(d) dplyr::rename(employed_share_by_gender(d, pubsec), pubsec = share)
  ),
  pubfed = list(
    sources = may_basic,
    cols = c("age", "emp", "female", "pubfed"),
    summary = function(d) employed_share_by_gender(d, pubfed)
  ),
  pubst = list(
    sources = may_basic,
    cols = c("age", "emp", "female", "pubst"),
    summary = function(d) employed_share_by_gender(d, pubst)
  ),
  publoc = list(
    sources = may_basic,
    cols = c("age", "emp", "female", "publoc"),
    summary = function(d) employed_share_by_gender(d, publoc)
  ),

  # race/ethnicity shares of the population ages 16+
  hispanic = list(
    sources = may_basic,
    cols = c("age", "hispanic"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 16) |>
        dplyr::summarise(share = 100 * wmean(hispanic, wgt), .by = year)
    }
  ),
  wbho = list(sources = may_basic, cols = c("age", "wbho"), summary = function(d) {
    category_shares(dplyr::filter(d, age >= 16), wbho)
  }),
  wbhao = list(sources = may_basic, cols = c("age", "wbhao"), summary = function(d) {
    category_shares(dplyr::filter(d, age >= 16), wbhao)
  }),
  wbo_only = list(sources = may_basic, cols = c("age", "wbo_only"), summary = function(d) {
    category_shares(dplyr::filter(d, age >= 16), wbo_only)
  }),
  wbho_only = list(sources = may_basic, cols = c("age", "wbho_only"), summary = function(d) {
    category_shares(dplyr::filter(d, age >= 16), wbho_only)
  }),
  # the multiracial variables: one year (bar charts)
  wbhom = list(
    sources = basic_only,
    cols = c("age", "wbhom"),
    latest = TRUE,
    summary = function(d) category_shares(dplyr::filter(d, age >= 16), wbhom)
  ),
  wbhaom = list(
    sources = basic_only,
    cols = c("age", "wbhaom"),
    latest = TRUE,
    summary = function(d) category_shares(dplyr::filter(d, age >= 16), wbhaom)
  ),

  # median real hourly wage by gender (positive wages, ages 16+)
  wage = list(
    sources = may_org,
    cols = c("age", "female", "wage"),
    summary = function(d) {
      d |>
        dplyr::filter(wage > 0, age >= 16) |>
        dplyr::summarise(wage = weighted_median(wage, wgt), .by = c(year, female))
    },
    finish = function(d, cpi, end_year) deflate(d, wage, cpi, end_year)
  ),

  # mean real hourly wage, adjusted vs unadjusted (ages 16+; zero wages dropped from wage only, as in Stata)
  wage_noadj = list(
    sources = may_org,
    cols = c("age", "wage", "wage_noadj"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 16) |>
        dplyr::mutate(wage = dplyr::na_if(wage, 0)) |>
        dplyr::summarise(dplyr::across(c(wage, wage_noadj), ~ wmean(.x, wgt)), .by = year)
    },
    finish = function(d, cpi, end_year) deflate(d, c(wage, wage_noadj), cpi, end_year)
  ),

  # median real hourly wage with and without overtime, tips and commissions (ages 16+, zeros dropped)
  wageotc = list(
    sources = may_org,
    cols = c("age", "wage", "wageotc"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 16) |>
        dplyr::mutate(dplyr::across(c(wage, wageotc), ~ dplyr::na_if(.x, 0))) |>
        dplyr::summarise(dplyr::across(c(wage, wageotc), ~ weighted_median(.x, wgt)), .by = year)
    },
    finish = function(d, cpi, end_year) deflate(d, c(wage, wageotc), cpi, end_year)
  ),

  # earnings-sample shares, ages 16-64, by gender
  paidhre = list(sources = may_org, cols = c("age", "female", "paidhre"), summary = function(d) {
    share_by_gender(d, paidhre)
  }),
  tc_weekpay = list(
    sources = may_org,
    cols = c("age", "female", "tc_weekpay"),
    summary = function(d) share_by_gender(d, tc_weekpay)
  ),
  otcrec = list(sources = org_only, cols = c("age", "female", "otcrec"), summary = function(d) {
    share_by_gender(d, otcrec)
  }),

  # BLS-allocated earnings, ages 16-64
  a_earnhour = list(
    sources = org_only,
    cols = c("age", "a_earnhour"),
    summary = function(d) {
      d |>
        dplyr::filter(!is.na(a_earnhour), age >= 16, age <= 64) |>
        dplyr::summarise(share = 100 * wmean(a_earnhour, wgt), .by = year)
    }
  ),
  a_weekpay = list(
    sources = org_only,
    cols = c("age", "a_weekpay"),
    summary = function(d) {
      d |>
        dplyr::filter(!is.na(a_weekpay), age >= 16, age <= 64) |>
        dplyr::summarise(share = 100 * wmean(a_weekpay, wgt), .by = year)
    }
  ),

  # union membership and representation among wage and salary workers ages 16+
  union = list(
    sources = may_org_union,
    cols = c("age", "selfemp", "unmem", "union"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 16, selfemp == 0) |>
        dplyr::summarise(dplyr::across(c(unmem, union), ~ 100 * wmean(.x, wgt)), .by = year)
    }
  ),

  # union membership by gender among wage and salary workers ages 16+
  unmem = list(
    sources = may_org_union,
    cols = c("age", "selfemp", "female", "unmem"),
    summary = function(d) {
      d |>
        dplyr::filter(age >= 16, selfemp == 0) |>
        dplyr::summarise(unmem = 100 * wmean(unmem, wgt), .by = c(year, female))
    }
  ),

  # unweighted sample sizes of 16-64 year olds by identified CBSA and county (maps)
  cbsafips = list(
    sources = basic_only,
    cols = c("age", "cbsafips"),
    latest = TRUE,
    summary = function(d) {
      d |>
        dplyr::filter(age >= 16, age <= 64, !is.na(cbsafips), cbsafips != 0) |>
        dplyr::count(year, cbsafips)
    }
  ),
  countyfips = list(
    sources = basic_only,
    cols = c("age", "statefips", "countyfips"),
    latest = TRUE,
    summary = function(d) {
      d |>
        dplyr::filter(age >= 16, age <= 64, !is.na(countyfips), countyfips != 0) |>
        dplyr::count(year, county = statefips * 1000 + countyfips)
    }
  )
)

# ---- per year: every figure using this sample-year ------------------------------

#' The figure summaries for one extract year: one row per figure that uses
#' this sample and year, with its summary table in `data`.
figure_summaries_year <- function(extract, sample) {
  empty <- tibble::tibble(figure = character(), data = list())
  if (nrow(extract) == 0) {
    return(empty)
  }
  yr <- unique(extract$year)
  # figures whose sources include this sample-year
  uses <- purrr::keep(
    figure_specs,
    ~ !is.null(.x$sources[[sample]]) &&
      yr >= .x$sources[[sample]]$years[1] &&
      yr <= .x$sources[[sample]]$years[2]
  )
  if (length(uses) == 0) {
    return(empty)
  }
  purrr::imap(uses, function(spec, figure) {
    # only the columns this figure needs, with its weight as `wgt`
    d <- extract[, intersect(c("year", spec$cols), names(extract))]
    d$wgt <- extract[[spec$sources[[sample]]$wgt]]
    tibble::tibble(figure = figure, data = list(spec$summary(d)))
  }) |>
    dplyr::bind_rows()
}

#' The last complete year of monthly data: the figures stop there, so a
#' partial year never shows up as a dip or spike.
figure_end_year <- function(release) {
  if (release$latest_month == 12) release$latest_year else release$latest_year - 1L
}

#' State codes and names for the state maps: FIPS, Census code, region and
#' division, each with its value label.
figure_states <- function(state_geocodes, value_labels) {
  label_of <- function(var, codes) {
    labels <- value_labels[value_labels$variable == var, ]
    labels$label[match(codes, labels$value)]
  }
  state_geocodes |>
    dplyr::filter(statefips <= 56) |>
    dplyr::mutate(
      state = label_of("statefips", statefips),
      region_name = label_of("region", region),
      division_name = label_of("division", division)
    )
}

#' Combine each figure's years, keep complete years (or only the end year
#' for one-year figures), apply its finish step, and write one CSV per
#' figure plus states.csv to `out_dir` (format = "file" target).
write_figure_data <- function(summaries, cpi, states, end_year, out_dir) {
  fs::dir_create(out_dir)
  files <- summaries |>
    dplyr::summarise(data = list(dplyr::bind_rows(data)), .by = figure) |>
    purrr::pmap_chr(function(figure, data) {
      spec <- figure_specs[[figure]]
      data <- if (isTRUE(spec$latest)) {
        dplyr::filter(data, year == end_year)
      } else {
        dplyr::filter(data, year <= end_year)
      }
      if (!is.null(spec$finish)) {
        data <- spec$finish(data, cpi, end_year)
      }
      path <- file.path(out_dir, paste0(figure, ".csv"))
      readr::write_csv(dplyr::arrange(data, year), path, na = "")
      path
    })
  states_path <- file.path(out_dir, "states.csv")
  readr::write_csv(states, states_path, na = "")
  sort(c(files, states_path))
}
