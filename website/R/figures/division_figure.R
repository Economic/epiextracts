source("R/figure_helpers.R")

# the nine Census divisions
division_states <- figure_data_fun("states") |>
  dplyr::transmute(id = statefips, division = factor(division_name, levels = unique(division_name[order(division)])))

choropleth_fun(map_shapes_fun("states"), division_states, "division") +
  scale_fill_brewer(palette = "Set1", na.translate = FALSE, name = NULL) +
  guides(fill = guide_legend(nrow = 3))
