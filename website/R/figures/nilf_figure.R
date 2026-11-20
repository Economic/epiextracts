source("R/figure_helpers.R")

# share of the prime-age (25-54) population not in the labor force, by gender
nilf_figdata <- figure_data_fun("nilf") |>
  dplyr::mutate(gender = gender_fun(female))

line_figure_fun(nilf_figdata, "share", "gender", c(Male = set1[["purple"]], Female = set1[["blue"]]),
                title = "Share of prime-age population not in the labor force, by gender",
                y_breaks = seq(0, 50, 10), label_year = 2009, nudge = c(Male = -3, Female = 3))
