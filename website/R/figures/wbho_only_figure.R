source("R/figure_helpers.R")

# population shares by race/ethnicity, ages 16+, built by the R pipeline
wbho_only_names <- c("White only", "Black only", "Hispanic", "Other")
wbho_only_figdata <- figure_data_fun("wbho_only") |>
  dplyr::mutate(group = factor(wbho_only_names[category], levels = wbho_only_names))

line_figure_fun(wbho_only_figdata, "share", "group", setNames(unname(set1[c("red", "blue", "green", "purple")]), wbho_only_names),
                title = "Share of population by race/ethnicity, ages 16 and over",
                y_breaks = seq(0, 100, 20), x_breaks = seq(1975, 2030, 5),
                nudge = c(`Black only` = 1.2, Other = -1.2))
