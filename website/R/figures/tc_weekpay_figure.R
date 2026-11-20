source("R/figure_helpers.R")

# share of earners with top-coded weekly pay, ages 16-64, by gender
tc_weekpay_figdata <- figure_data_fun("tc_weekpay") |>
  dplyr::mutate(gender = gender_fun(female))

line_figure_fun(tc_weekpay_figdata, "share", "gender", c(Male = set1[["purple"]], Female = set1[["blue"]]),
                title = "Share of earners with top-coded weekly pay, ages 16-64",
                y_breaks = seq(0, 10, 2), label_year = 2013, nudge = c(Male = 0.7, Female = -0.7))
