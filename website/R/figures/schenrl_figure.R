source("R/figure_helpers.R")

# school enrollment by age group, from 1984
schenrl_figdata <- figure_data_fun("schenrl")

line_figure_fun(schenrl_figdata, "share", "age_group",
                c(`Ages 16-21` = set1[["red"]], `Ages 22-24` = set1[["blue"]],
                  `Ages 25-39` = set1[["green"]], `Ages 40-54` = set1[["purple"]]),
                title = "Share of individuals enrolled in school, by age group",
                y_breaks = seq(0, 100, 20), x_breaks = seq(1985, 2030, 5),
                nudge = c(`Ages 25-39` = 1.5, `Ages 40-54` = -1.5))
