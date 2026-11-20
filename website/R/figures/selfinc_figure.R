source("R/figure_helpers.R")

# share of employed workers 16-64, by gender, built by the R pipeline
selfinc_figdata <- figure_data_fun("selfinc") |>
  dplyr::mutate(gender = gender_fun(female))

# survey changes break the series: May to Basic (1976), 1989 and 1994 redesigns
line_figure_fun(selfinc_figdata, "share", "gender", c(Male = set1[["purple"]], Female = set1[["blue"]]),
                title = "Incorporated self-employed share of workforce, ages 16-64, by gender",
                y_breaks = seq(0, 25, 5), x_breaks = seq(1990, 2030, 5),
                label_year = 2014, nudge = c(Male = 1, Female = -1), era_breaks = c(1975, 1988, 1993))
