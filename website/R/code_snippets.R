# R code shown on each variable page: the recode function each data source
# runs (r_pilot/variable_functions.csv), plus the pipeline helpers it calls,
# read straight from r_pilot/R/ at build time so a page can't fall behind
# the code. Replaces code/docs/generate_r_snippets.R and code/docs/r_snippets/.
library(dplyr)
library(purrr)

r_pilot_dir <- file.path("..", "r_pilot")

# data sources in page order, with the samples and years each one covers
source_info <- tibble::tribble(
  ~source,        ~title,                                  ~samples,
  "census_basic", "Basic and ORG, Census files (1994+)",   c("basic", "org"),
  "unicon_basic", "Basic and ORG, Unicon files (1976-1993)", c("basic", "org"),
  "unicon_may",   "May, Unicon files (1973-1981)",         "may",
  "census_march", "March, Census files (1998+)",           "march",
  "unicon_march", "March, Unicon files (1962-1997)",       "march"
)

# placeholders for sources where Stata has no branch: the variable is
# missing (or empty) there, so the page shows no code for that source
placeholder_functions <- c("unicon_missing", "unicon_blank")

# helpers too general to repeat on every page (missing-value and storage utilities)
skip_helpers <- c("nonnegative", "stata_store", "float_round", "in_window")

# every top-level function in r_pilot/R: its source text, including the
# comment block right above it, and the function object (to find its callees)
read_pipeline_functions_fun <- function(dir = file.path(r_pilot_dir, "R")) {
  list.files(dir, pattern = "\\.R$", full.names = TRUE, recursive = TRUE) |>
    map(function(file) {
      lines <- readLines(file, warn = FALSE)
      exprs <- parse(file, keep.source = TRUE)
      srefs <- attr(exprs, "srcref")
      # keep only `name <- function(...)` definitions
      is_fn <- map_lgl(as.list(exprs), ~ is.call(.x) && as.character(.x[[1]]) %in% c("<-", "=") &&
                         is.symbol(.x[[2]]) && is.call(.x[[3]]) && identical(.x[[3]][[1]], as.name("function")))
      map(which(is_fn), function(i) {
        start <- srefs[[i]][1]
        # absorb the contiguous comment block above the definition
        while (start > 1 && grepl("^\\s*#", lines[start - 1])) start <- start - 1
        list(name = as.character(exprs[[i]][[2]]),
             text = paste(lines[start:srefs[[i]][3]], collapse = "\n"),
             fn = eval(exprs[[i]][[3]], envir = baseenv()))
      })
    }) |>
    list_flatten() |>
    (\(x) set_names(x, map_chr(x, "name")))()
}

# stop the build if the registry names a function r_pilot/R doesn't define
check_functions_fun <- function(var_functions, pipeline_functions) {
  unknown <- setdiff(var_functions$fn, c(names(pipeline_functions), placeholder_functions))
  if (length(unknown) > 0) stop("variable_functions.csv names undefined functions: ", paste(unknown, collapse = ", "))
  invisible(var_functions)
}

# a function plus the pipeline functions it calls directly, in that order
function_with_helpers_fun <- function(name, pipeline_functions) {
  calls <- codetools::findGlobals(pipeline_functions[[name]]$fn, merge = FALSE)$functions
  helpers <- setdiff(intersect(calls, names(pipeline_functions)), c(name, skip_helpers))
  c(name, helpers)
}

# the recode functions of the unpublished intermediate variables (e.g.
# raw_age) a function reads, for one data source, innermost first: they hold
# the raw Census/Unicon columns, which the published variable's own function
# never names
intermediate_functions_fun <- function(name, src, intermediates, var_functions, pipeline_functions) {
  # arguments that are intermediate variables; once followed, an intermediate
  # is dropped from the list, since a raw column can share its name (ptwk
  # reads the raw ptwk)
  inputs <- intersect(names(formals(pipeline_functions[[name]]$fn)), intermediates)
  remaining <- setdiff(intermediates, inputs)
  # each one's function for this source, after the ones it reads in turn
  fns <- var_functions$fn[var_functions$variable %in% inputs & var_functions$source == src]
  fns <- setdiff(fns, placeholder_functions)
  unique(unlist(map(fns, ~ c(
    intermediate_functions_fun(.x, src, remaining, var_functions, pipeline_functions),
    function_with_helpers_fun(.x, pipeline_functions)
  ))))
}

# the snippets for one variable: one entry per distinct set of functions,
# titled by the data sources that share it; sources outside the variable's
# samples are left out. Intermediate variables' functions come first
variable_snippets_fun <- function(var, var_samples, var_functions, pipeline_functions, intermediates = character(0)) {
  source_info |>
    filter(map_lgl(samples, ~ any(.x %in% var_samples))) |>
    left_join(filter(var_functions, variable == var), by = "source") |>
    filter(!is.na(fn), !fn %in% placeholder_functions) |>
    mutate(functions = map2(fn, source, ~ unique(c(
      intermediate_functions_fun(.x, .y, intermediates, var_functions, pipeline_functions),
      function_with_helpers_fun(.x, pipeline_functions)
    ))),
           key = map_chr(functions, ~ paste(.x, collapse = ";"))) |>
    # sources running the same code share one block
    summarise(title = paste(title, collapse = "; "), functions = functions[1], .by = key) |>
    mutate(code = map_chr(functions, ~ paste(map_chr(.x, \(f) pipeline_functions[[f]]$text), collapse = "\n\n")))
}
