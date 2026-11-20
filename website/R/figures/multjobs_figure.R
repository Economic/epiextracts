source("R/figure_helpers.R")

# multiple jobholders among workers 16+, by gender (asked from 1994)
multjobs_figdata <- figure_data_fun("multjobs") |>
  dplyr::filter(year >= 1994) |>
  dplyr::mutate(gender = gender_fun(female))

line_figure_fun(multjobs_figdata, "share", "gender", c(Male = set1[["purple"]], Female = set1[["blue"]]),
                title = "Share of workforce with multiple jobs, by gender",
                y_breaks = seq(0, 12, 2), x_breaks = seq(1995, 2030, 5),
                label_year = 2014, nudge = c(Male = -0.7, Female = 0.7))
