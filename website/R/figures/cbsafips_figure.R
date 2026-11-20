source("R/figure_helpers.R")

# unweighted sample size of 16-64 year olds in each identified CBSA, latest complete year
cbsa_counts <- figure_data_fun("cbsafips") |>
  dplyr::rename(id = cbsafips)

# state outlines under the CBSAs, for orientation
ggplot() +
  geom_sf(data = map_shapes_fun("states"), fill = "grey95", color = "white", linewidth = 0.2) +
  geom_sf(data = merge(map_shapes_fun("cbsas"), cbsa_counts, by = "id"), aes(fill = n), color = NA) +
  scale_fill_distiller(palette = "BrBG", direction = 1, trans = "log10", labels = scales::label_comma(), name = "Sample size") +
  labs(title = paste("CBSA identified sample sizes of individuals ages 16-64 in", unique(cbsa_counts$year))) +
  theme_void() +
  theme(legend.position = "bottom", legend.key.width = unit(2, "cm"))
