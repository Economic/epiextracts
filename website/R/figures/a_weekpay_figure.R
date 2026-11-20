source("R/figure_helpers.R")

# share of workers 16-64 with BLS-allocated weekly earnings; 1994 is left out
# (no allocation flags), and the 1989 change breaks the series
a_weekpay_figdata <- figure_data_fun("a_weekpay") |>
  dplyr::filter(year != 1994)
a_weekpay_figdata$group <- "Allocated"

line_figure_fun(a_weekpay_figdata, "share", "group", c(Allocated = set1[["purple"]]),
                title = "Share of workforce with BLS allocated weekly earnings, ages 16-64",
                y_breaks = seq(0, 50, 10), x_breaks = seq(1980, 2030, 5),
                label_year = 2005, nudge = 4, era_breaks = c(1988, 1994))
