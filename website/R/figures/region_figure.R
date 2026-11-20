source("R/figure_helpers.R")

# the four Census regions
region_states <- figure_data_fun("states") |>
  dplyr::transmute(id = statefips, region = factor(region_name, levels = unique(region_name[order(region)])))

choropleth_fun(map_shapes_fun("states"), region_states, "region") +
  scale_fill_manual(values = unname(set1[c("red", "blue", "green", "purple")]), na.translate = FALSE, name = NULL)
