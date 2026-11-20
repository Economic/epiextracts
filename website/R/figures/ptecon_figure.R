source("R/figure_helpers.R")

# part-time for economic reasons as a share of the employed, by race/ethnicity
ptecon_figdata <- figure_data_fun("ptecon") |>
  dplyr::mutate(group = factor(c("White", "Black", "Hispanic", "Other")[wbho], levels = c("White", "Black", "Hispanic", "Other")))

# the 1994 redesign breaks each series
line_figure_fun(ptecon_figdata, "share", "group",
                c(White = set1[["red"]], Black = set1[["blue"]], Hispanic = set1[["green"]], Other = set1[["purple"]]),
                title = "Working part-time for economic reasons as a share of employment",
                y_breaks = seq(0, 12, 2), x_breaks = seq(1990, 2030, 5), era_breaks = 1993,
                nudge = c(White = -0.4, Other = 0.4))
