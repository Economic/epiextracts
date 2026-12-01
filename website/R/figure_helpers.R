# Shared pieces of the variable-page figures (R/figures/*_figure.R). The data
# are small yearly tables the R pipeline writes to data/figures/ (tar_make in
# r_pilot/, R/docs/figures.R there).
library(ggplot2)

# ColorBrewer Set1, the palette the Stata figures used
set1 <- c(red = "#E41A1C", blue = "#377EB8", green = "#4DAF4A", purple = "#984EA3",
          orange = "#FF7F00", brown = "#A65628", pink = "#F781BF")

# one figure's data table
figure_data_fun <- function(name) read.csv(file.path("data/figures", paste0(name, ".csv")))

# value labels of a variable (code -> label), from the pipeline's docs metadata
value_label_fun <- function(var, codes) {
  labels <- read.csv("data/metadata/value_labels.csv")
  labels <- labels[labels$variable == var, ]
  labels$label[match(codes, labels$value)]
}

# Male/Female from the female dummy
gender_fun <- function(female) factor(ifelse(female == 1, "Female", "Male"), levels = c("Male", "Female"))

# y axis in the Stata figures' style: the top tick carries the unit
top_unit_labels_fun <- function(unit = "%") function(x) ifelse(x == max(x, na.rm = TRUE), paste0(x, unit), x)

# Lines by group, each labelled in its own color, with no legend.
#   y, group:     column names
#   label_year:   year where the labels sit, nudged by `nudge` (named by
#                 group); NULL puts them just past each line's last year
#   era_breaks:   last years before a break in the series (lines are not
#                 joined across them, e.g. survey redesigns)
line_figure_fun <- function(d, y, group, colors, title, y_breaks, x_breaks = seq(1975, 2030, 5),
                            label_year = NULL, nudge = 0, era_breaks = NULL, y_labels = top_unit_labels_fun()) {
  d$.y <- d[[y]]
  d$.group <- d[[group]]
  # separate line segments across series breaks
  d$.era <- if (is.null(era_breaks)) 1 else cut(d$year, c(-Inf, era_breaks, Inf))

  # labels at one year, or just past each line's end
  if (is.null(label_year)) {
    labels <- dplyr::slice_max(dplyr::filter(d, !is.na(.y)), year, by = .group)
    labels$year <- labels$year + 0.5
    hjust <- 0
    x_expand <- expansion(add = c(1, 9))
  } else {
    labels <- dplyr::filter(d, year == label_year)
    hjust <- 0.5
    x_expand <- expansion(add = 1)
  }
  shift <- if (length(nudge) > 1) unname(nudge[as.character(labels$.group)]) else nudge
  labels$.y <- labels$.y + dplyr::coalesce(shift, 0)

  # ticks only within the data's years; the y axis stretches to fit the data
  x_breaks <- x_breaks[x_breaks <= max(d$year)]
  y_limits <- range(c(y_breaks, d$.y, labels$.y), na.rm = TRUE)

  ggplot(d, aes(year, .y, color = .group, group = interaction(.group, .era))) +
    geom_line(na.rm = TRUE) +
    geom_text(data = labels, aes(label = .group), hjust = hjust, size = 3.5, lineheight = 0.9) +
    scale_color_manual(values = colors, guide = "none") +
    scale_x_continuous(breaks = x_breaks, expand = x_expand) +
    scale_y_continuous(breaks = y_breaks, labels = y_labels, limits = y_limits) +
    labs(x = NULL, y = NULL, title = title) +
    theme_minimal()
}

# Shares of the population by category in one year, as labelled bars
bar_shares_fun <- function(d, var, title, colors) {
  d$label <- factor(value_label_fun(var, d$category), levels = value_label_fun(var, sort(d$category)))
  ggplot(d, aes(label, share, fill = label)) +
    geom_col(width = 0.7) +
    geom_text(aes(label = sprintf("%.1f%%", share), color = label), vjust = -0.5, size = 3.5) +
    scale_fill_manual(values = unname(colors), guide = "none") +
    scale_color_manual(values = unname(colors), guide = "none") +
    scale_y_continuous(breaks = seq(0, 60, 20), labels = top_unit_labels_fun(), limits = c(0, 67)) +
    labs(x = NULL, y = NULL, title = paste0(title, ", ", unique(d$year))) +
    theme_minimal() +
    theme(panel.grid.major.x = element_blank())
}

# shapes of the states, counties or CBSAs (saved by R/map_shapes.R), keyed by `id`
map_shapes_fun <- function(shape) {
  # sf's methods (merge, plotting) are registered when its namespace loads
  loadNamespace("sf")
  readRDS(file.path("data/shapes", paste0(shape, ".rds")))
}

# tile map position of each state (column, row), from statefips
state_tiles <- data.frame(
  statefips = c(2, 23, 55, 50, 33, 53, 16, 30, 38, 27, 17, 26, 36, 25, 41, 32, 56, 46, 19, 18, 39, 42, 34, 9, 44,
                6, 49, 8, 31, 29, 21, 54, 51, 24, 10, 4, 35, 20, 5, 47, 37, 45, 11, 40, 22, 28, 1, 13, 15, 48, 12),
  col = c(1, 12, 7, 11, 12, 2, 3, 4, 5, 6, 7, 8, 10, 11, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
          2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 3, 4, 5, 6, 7, 8, 9, 10, 5, 6, 7, 8, 9, 2, 5, 10),
  row = c(1, 1, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4,
          5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7, 7, 7, 7, 7, 8, 8, 8)
)

# every state as a labelled tile (the Stata figures used a hex map)
state_tile_map_fun <- function(states, label) {
  d <- merge(state_tiles, states, by = "statefips")
  d$label <- label(d)
  ggplot(d, aes(col, -row)) +
    geom_tile(fill = "#DCE6F0", color = "white", linewidth = 1, width = 0.95, height = 0.95) +
    geom_text(aes(label = label), size = 2.6) +
    coord_equal() +
    theme_void()
}

# a choropleth: shapes filled by a column of `d`, joined on id
choropleth_fun <- function(shapes, d, fill, title = NULL, legend_title = NULL) {
  shapes <- merge(shapes, d, by = "id", all.x = TRUE)
  ggplot(shapes) +
    geom_sf(aes(fill = .data[[fill]]), color = "white", linewidth = 0.1) +
    labs(title = title, fill = legend_title) +
    theme_void() +
    theme(legend.position = "bottom")
}
