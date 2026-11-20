source("R/figure_helpers.R")

# share of employed workers 16-64, by gender, built by the R pipeline
pubfed_figdata <- figure_data_fun("pubfed") |>
  dplyr::mutate(gender = gender_fun(female))

# survey changes break the series: May to Basic (1976), 1989 and 1994 redesigns
line_figure_fun(pubfed_figdata, "share", "gender", c(Male = set1[["purple"]], Female = set1[["blue"]]),
                title = "Federal government share of workforce, ages 16-64, by gender",
                y_breaks = seq(0, 25, 5), x_breaks = seq(1985, 2030, 5),
                label_year = 2014, nudge = c(Male = 1, Female = -1), era_breaks = c(1975, 1988, 1993))
