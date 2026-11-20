source("R/figure_helpers.R")

# unemployment rates of Black and non-Black workers
unemp_figdata <- figure_data_fun("unemp") |>
  dplyr::mutate(group = ifelse(group == "black", "Black", "Non-Black"))

line_figure_fun(unemp_figdata, "rate", "group", c(Black = set1[["red"]], `Non-Black` = set1[["blue"]]),
                title = "Unemployment rates by race",
                y_breaks = seq(0, 25, 5), label_year = 1996, nudge = c(Black = 2, `Non-Black` = -2))
