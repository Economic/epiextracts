source("R/figure_helpers.R")

# share of hourly earners receiving overtime, tips or commissions, by gender (asked from 1994)
otcrec_figdata <- figure_data_fun("otcrec") |>
  dplyr::filter(year >= 1994) |>
  dplyr::mutate(gender = gender_fun(female))

line_figure_fun(otcrec_figdata, "share", "gender", c(Male = set1[["purple"]], Female = set1[["blue"]]),
                title = "Share of hourly earners receiving overtime/tips/commissions",
                y_breaks = seq(0, 30, 5), x_breaks = seq(1995, 2030, 5),
                label_year = 2015, nudge = c(Male = 1.5, Female = -2))
