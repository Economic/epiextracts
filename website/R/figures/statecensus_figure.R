source("R/figure_helpers.R")

# each state's postal abbreviation and Census code (statecensus)
state_tile_map_fun(figure_data_fun("states"), \(d) paste(d$state, "-", d$statecensus))
