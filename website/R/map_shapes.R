# Download the map shapes for the geography figures once and save them in
# data/shapes/ (Census cartographic boundary files, 1:20 million, via tigris).
# Alaska and Hawaii are moved below the lower 48. Rerun only to update the
# boundary vintage. Run from website/: Rscript R/map_shapes.R
library(sf)

shapes_dir <- "data/shapes"
vintage <- 2023
dir.create(shapes_dir, showWarnings = FALSE, recursive = TRUE)

# states, counties and CBSAs; keep only the id and name columns
save_shape_fun <- function(shape, id, file) {
  shape |>
    tigris::shift_geometry() |>
    dplyr::transmute(id = as.integer(.data[[id]]), name = NAME) |>
    saveRDS(file.path(shapes_dir, file))
}

save_shape_fun(tigris::states(cb = TRUE, resolution = "20m", year = vintage, progress_bar = FALSE), "STATEFP", "states.rds")
save_shape_fun(tigris::counties(cb = TRUE, resolution = "20m", year = vintage, progress_bar = FALSE), "GEOID", "counties.rds")
save_shape_fun(tigris::core_based_statistical_areas(cb = TRUE, resolution = "20m", year = vintage, progress_bar = FALSE), "GEOID", "cbsas.rds")
