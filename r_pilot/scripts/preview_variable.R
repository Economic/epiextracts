# Preview one variable on one cached year, without a build (replaces
# code/test_variable.do). Run from r_pilot/:
#   Rscript scripts/preview_variable.R <variable> [sample] [year] [months]
# e.g.
#   Rscript scripts/preview_variable.R schenrl basic 2013
#   Rscript scripts/preview_variable.R wage org 2024 1-3
# sample: basic (default), org, may or march; year: defaults to the latest
# year in config/release.yml; months: one month (3), a range (1-3) or a
# list (1,4,7). Prints the monthly missing counts and ranges, the values
# with their labels, a crosstab with the raw columns the function reads,
# and the same months of the year before. Needs the raw cache and the
# context objects of an earlier tar_make(); seconds for a Basic year.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) {
  stop("usage: Rscript scripts/preview_variable.R <variable> [sample] [year] [months]")
}

# the pipeline's settings, registry and functions, as _targets.R sets them up
suppressMessages(targets::tar_load_globals())

variable <- args[1]
sample <- if (length(args) >= 2) args[2] else "basic"
year <- if (length(args) >= 3) as.integer(args[3]) else NULL

# months: "3", "1-3" or "1,4,7"
months <- NULL
if (length(args) >= 4) {
  months <- if (grepl("-", args[4])) {
    ends <- as.integer(strsplit(args[4], "-")[[1]])
    seq(ends[1], ends[2])
  } else {
    as.integer(strsplit(args[4], ",")[[1]])
  }
}

# registry, labels, cache and the last build's context come from the
# loaded pipeline (preview_variable()'s defaults)
preview_variable(variable, sample, year, months) |>
  print()
