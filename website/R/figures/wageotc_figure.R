source("R/figure_helpers.R")

# median real wages with and without overtime, tips and commissions, in end-year dollars
wageotc_figdata <- figure_data_fun("wageotc") |>
  tidyr::pivot_longer(c(wage, wageotc), names_to = "variable", values_to = "wage")

line_figure_fun(wageotc_figdata, "wage", "variable", c(wage = set1[["purple"]], wageotc = set1[["blue"]]),
                title = paste0("Median real wages (in ", max(wageotc_figdata$year), "$)"),
                y_breaks = seq(12, 26, 2), label_year = 2008, nudge = c(wage = -0.8, wageotc = 1),
                y_labels = scales::label_dollar(accuracy = 1))
