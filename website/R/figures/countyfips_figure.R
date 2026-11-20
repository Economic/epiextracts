source("R/figure_helpers.R")

# unweighted sample size of 16-64 year olds in each identified county, latest complete year
county_counts <- figure_data_fun("countyfips") |>
  dplyr::rename(id = county)

choropleth_fun(map_shapes_fun("counties"), county_counts, "n", legend_title = "Sample size",
               title = paste("County identified sample sizes of individuals ages 16-64 in", unique(county_counts$year))) +
  scale_fill_distiller(palette = "BrBG", direction = 1, trans = "log10", labels = scales::label_comma(), na.value = "grey95") +
  theme(legend.key.width = unit(2, "cm"))
