source("R/figure_helpers.R")

# population shares by race/ethnicity, ages 16+, built by the R pipeline
wbho_names <- c("White", "Black", "Hispanic", "Other")
wbho_figdata <- figure_data_fun("wbho") |>
  dplyr::mutate(group = factor(wbho_names[category], levels = wbho_names))

line_figure_fun(wbho_figdata, "share", "group", setNames(unname(set1[c("red", "blue", "green", "purple")]), wbho_names),
                title = "Share of population by race/ethnicity, ages 16 and over",
                y_breaks = seq(0, 100, 20), x_breaks = seq(1975, 2030, 5))
