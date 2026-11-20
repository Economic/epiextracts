source("R/figure_helpers.R")

# population shares by race/ethnicity in the latest complete year, ages 16+
bar_shares_fun(figure_data_fun("wbhaom"), "wbhaom",
               title = "Share of population by race/ethnicity, ages 16 and over",
               colors = set1[c("blue", "red", "green", "purple", "orange", "pink")])
