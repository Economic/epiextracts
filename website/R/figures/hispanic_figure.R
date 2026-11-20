source("R/figure_helpers.R")

# Hispanic share of the population 16+, built by the R pipeline
hispanic_figdata <- figure_data_fun("hispanic")
hispanic_figdata$group <- "Hispanic"

line_figure_fun(hispanic_figdata, "share", "group", c(Hispanic = set1[["green"]]),
                title = "Hispanic share of population, ages 16 and over",
                y_breaks = seq(0, 50, 10))
