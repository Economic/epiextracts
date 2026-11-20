source("R/figure_helpers.R")

# share of men ages 18+ who are veterans, built by the R pipeline
veteran_figdata <- figure_data_fun("veteran")
veteran_figdata$group <- "Veterans"

line_figure_fun(veteran_figdata, "share", "group", c(Veterans = set1[["purple"]]),
                title = "Veteran status of men, ages 18 and above",
                y_breaks = seq(0, 50, 10), label_year = 1990, nudge = 3)
