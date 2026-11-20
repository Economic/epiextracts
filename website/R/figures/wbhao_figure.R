source("R/figure_helpers.R")

# population shares by race/ethnicity, ages 16+, built by the R pipeline
wbhao_names <- c("White", "Black", "Hispanic", "Asian", "Other")
wbhao_figdata <- figure_data_fun("wbhao") |>
  dplyr::mutate(group = factor(wbhao_names[category], levels = wbhao_names))

line_figure_fun(wbhao_figdata, "share", "group", setNames(unname(set1[c("red", "blue", "green", "purple", "orange")]), wbhao_names),
                title = "Share of population by race/ethnicity, ages 16 and over",
                y_breaks = seq(0, 100, 20), x_breaks = seq(1975, 2030, 5))
