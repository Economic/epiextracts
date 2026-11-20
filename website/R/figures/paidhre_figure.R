source("R/figure_helpers.R")

# share of workers 16-64 paid by the hour, by gender
paidhre_figdata <- figure_data_fun("paidhre") |>
  dplyr::mutate(gender = gender_fun(female))

# May to ORG (1979) and the 1994 redesign break the series
line_figure_fun(paidhre_figdata, "share", "gender", c(Male = set1[["purple"]], Female = set1[["blue"]]),
                title = "Share of workforce paid by the hour, ages 16-64, by gender",
                y_breaks = seq(0, 100, 20), label_year = 2013, nudge = c(Male = -5, Female = 5),
                era_breaks = c(1978, 1993))
