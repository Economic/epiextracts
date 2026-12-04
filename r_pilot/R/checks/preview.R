# One-year preview of a variable (replaces Stata's code/test_variable.do):
# runs a variable's recode on one cached year, or a few months of it, and
# summarises the result, in seconds and without a build. Only the variable,
# the registry variables it reads and the sample's universe rules are
# computed, from just the raw columns these need. Run with
#   Rscript scripts/preview_variable.R <variable> [sample] [year] [months]
# or in the console: targets::tar_load_globals(), then
# preview_variable("schenrl", "basic", 2013).
# The wage stage's hours imputation and top-codes depend on everyone in the
# table, so for wage-stage variables a preview of a few months, or of a
# partial year (no trailing window), can differ slightly from the build.

#' The cached raw files of one sample's year (all months, or `months`).
preview_files <- function(cache_dir, sample, year, months = NULL) {
  prefix <- switch(
    sample,
    basic = "",
    # ORG 1979-1983 has its own Unicon files; later ORG comes from Basic
    org = if (year <= 1983) "org_" else "",
    may = "may_",
    march = "march_"
  )
  files <- list.files(
    file.path(cache_dir, "raw"),
    pattern = sprintf("^%s%d_[0-9]{2}\\.parquet$", prefix, year),
    full.names = TRUE
  )
  if (!is.null(months)) {
    files <- files[as.integer(sub(".*_([0-9]{2})\\.parquet$", "\\1", files)) %in% months]
  }
  if (length(files) == 0) {
    stop("no cached ", sample, " files for ", year, " in ", file.path(cache_dir, "raw"))
  }
  files
}

#' The data source a sample's year is read from.
preview_source <- function(sample, year) {
  switch(
    sample,
    basic = ,
    org = data_source(year),
    may = "unicon_may",
    march = if (year < census_march_first_year) "unicon_march" else "census_march"
  )
}

#' `variables` and every registry variable they read, through any depth.
variable_closure <- function(registry, recode_functions, variables, source) {
  inputs <- registry_inputs(registry, recode_functions, source)
  keep <- variables
  repeat {
    needed <- intersect(unique(unlist(inputs[keep])), registry$variable)
    if (all(needed %in% keep)) {
      return(keep)
    }
    keep <- union(keep, needed)
  }
}

#' One sample's year (or months) with `variable` computed: the raw columns
#' it needs, the sample's universe, then the basic and wage stages limited to
#' the variable and what it reads.
preview_data <- function(variable, sample, year, months, registry, recode_functions, context, cache_dir) {
  source <- preview_source(sample, year)
  files <- preview_files(cache_dir, sample, year, months)
  # ORG's universe filter reads these after the basic stage
  extra <- if (sample == "org") c("minsamp", "orgwgt", "age") else character(0)
  keep <- variable_closure(registry, recode_functions, c(variable, extra, "year", "month"), source)
  small <- registry[registry$variable %in% keep, ]

  # raw columns: the closure's inputs, plus what the universe filters read
  universe_columns <- switch(
    source,
    unicon_basic = ,
    unicon_may = ,
    unicon_march = "u_age",
    census_basic = c("peage", "prtage"),
    census_march = "m_a_age"
  )
  columns <- unique(c(registry_raw_columns(small, recode_functions, source), universe_columns))
  data <- read_raw_year(files, columns, context$telework_files)

  # each sample's universe, as the build applies it (R/build/years.R)
  data <- switch(
    sample,
    basic = ,
    org = filter_basic_universe(data),
    may = dplyr::filter(data, !is.na(u_age)),
    march = data[is.na(data[[universe_columns]]) | data[[universe_columns]] >= 0, ]
  )
  data <- run_stage(data, small, recode_functions, "basic", context, source = source)
  if (sample == "org") {
    data <- filter_org_universe(data)
  }
  if (any(small$stage == "wages")) {
    # the dynamic top-code step loops over every month of its period, so a
    # preview of a few months has empty ones (max() of nothing warns; the
    # build's full years never do)
    data <- withCallingHandlers(
      run_stage(data, small, recode_functions, "wages", context, source = source),
      warning = function(w) {
        if (grepl("no non-missing arguments to max", conditionMessage(w))) {
          invokeRestart("muffleWarning")
        }
      }
    )
  }
  data
}

#' Total variation distance between two vectors' value shares (0 = same
#' shares, 1 = no value in common), as the shift report measures it.
value_shift <- function(a, b) {
  a <- a[!is.na(a)]
  b <- b[!is.na(b)]
  if (length(a) == 0 || length(b) == 0) {
    return(NA_real_)
  }
  values <- union(unique(a), unique(b))
  share <- function(x) tabulate(match(x, values), length(values)) / length(x)
  sum(abs(share(a) - share(b))) / 2
}

#' Preview `variable` in one sample's year: monthly missing counts and
#' ranges, its values with their labels (when few), a crosstab with the raw
#' columns its function reads, and a comparison with the same months of the
#' year before. Returns a list (class variable_preview) that prints as a
#' report; `$data` holds the computed table. In the console, after
#' targets::tar_load_globals() from r_pilot/, only the first arguments are
#' needed, e.g. preview_variable("schenrl", "basic", 2013, months = 1:3):
#' the registry, value labels and cache come from the loaded pipeline, the
#' wage limits and lookups from the last build, and `year` defaults to the
#' latest year in config/release.yml.
preview_variable <- function(
  variable,
  sample = "basic",
  year = NULL,
  months = NULL,
  registry = NULL,
  recode_functions = NULL,
  context = NULL,
  value_labels = NULL,
  cache_dir = NULL,
  compare = TRUE
) {
  # anything not given comes from the pipeline tar_load_globals() loaded
  loaded <- function(name) {
    x <- get0(name, envir = globalenv())
    if (is.null(x)) {
      stop("run targets::tar_load_globals() from r_pilot/ first (or pass `", name, "`)")
    }
    x
  }
  registry <- registry %||% loaded("registry")
  recode_functions <- recode_functions %||% registry_functions(registry)
  value_labels <- value_labels %||% loaded("value_labels")
  cache_dir <- cache_dir %||% loaded("basic_config")$paths$cache
  year <- year %||% loaded("release_month")$latest_year
  # wage limits and lookups from the last build
  context <- context %||% targets::tar_read(extract_context)
  stopifnot(variable %in% registry$variable, sample %in% c("basic", "org", "may", "march"))
  data <- preview_data(variable, sample, year, months, registry, recode_functions, context, cache_dir)
  x <- data[[variable]]

  # per month: rows, missing, range
  by_month <- data |>
    dplyr::summarise(
      n = dplyr::n(),
      n_missing = sum(is.na(.data[[variable]])),
      share_missing = round(n_missing / n, 4),
      min = if (all(is.na(.data[[variable]]))) NA else min(.data[[variable]], na.rm = TRUE),
      max = if (all(is.na(.data[[variable]]))) NA else max(.data[[variable]], na.rm = TRUE),
      .by = month
    )

  # values and their labels, when there are few enough to list
  labels <- sample_value_labels(value_labels, sample, year)
  labels <- labels[labels$variable == variable, c("value", "label")]
  n_distinct <- dplyr::n_distinct(x, na.rm = TRUE)
  values <- if (n_distinct <= 50) {
    tibble::tibble(value = x) |>
      dplyr::count(value) |>
      dplyr::mutate(share = round(n / sum(n), 4)) |>
      dplyr::left_join(
        dplyr::mutate(labels, value = as.numeric(value)),
        by = "value"
      )
  }
  unlabelled <- if (nrow(labels) > 0 && !is.null(values)) {
    values$value[!is.na(values$value) & is.na(values$label)]
  }

  # crosstab with the raw columns the function reads directly
  source <- preview_source(sample, year)
  fn <- recode_functions[[source_fns(registry, source)[registry$variable == variable]]]
  raw_inputs <- intersect(names(formals(fn)), setdiff(names(data), registry$variable))
  raw_inputs <- setdiff(raw_inputs, c(file_columns, "year", "month"))
  crosstab <- if (length(raw_inputs) > 0) {
    data |>
      dplyr::count(dplyr::across(dplyr::all_of(c(raw_inputs, variable)))) |>
      dplyr::arrange(dplyr::desc(n)) |>
      utils::head(30)
  }

  # the same months of the year before, if cached
  previous <- NULL
  if (compare) {
    previous <- tryCatch(
      {
        before <- preview_data(
          variable,
          sample,
          year - 1,
          unique(data$month),
          registry,
          recode_functions,
          context,
          cache_dir
        )
        tibble::tibble(
          year = c(year - 1, year),
          n = c(nrow(before), nrow(data)),
          share_missing = round(c(mean(is.na(before[[variable]])), mean(is.na(x))), 4),
          mean = c(mean(before[[variable]], na.rm = TRUE), mean(x, na.rm = TRUE)),
          # year-to-year shift of the value shares (0-1), when values are few
          shift = c(NA, if (n_distinct <= 1000) round(value_shift(before[[variable]], x), 4) else NA)
        )
      },
      error = function(e) NULL
    )
  }

  structure(
    list(
      variable = variable,
      sample = sample,
      year = year,
      source = source,
      function_name = source_fns(registry, source)[registry$variable == variable],
      by_month = by_month,
      n_distinct = n_distinct,
      values = values,
      unlabelled = unlabelled,
      crosstab = crosstab,
      previous = previous,
      data = data[, unique(c("year", "month", raw_inputs, variable))]
    ),
    class = "variable_preview"
  )
}

#' Print a preview as a short report.
print.variable_preview <- function(x, ...) {
  cat(sprintf(
    "%s, %s %d (%s, %s)\n\n",
    x$variable,
    x$sample,
    x$year,
    x$source,
    x$function_name
  ))
  cat("By month:\n")
  print(as.data.frame(x$by_month), row.names = FALSE)
  cat("\nDistinct values:", x$n_distinct, "\n")
  if (!is.null(x$values)) {
    cat("\nValues:\n")
    print(as.data.frame(x$values), row.names = FALSE)
  }
  if (length(x$unlabelled) > 0) {
    cat("\nValues without a label:", paste(x$unlabelled, collapse = ", "), "\n")
  } else if (is.null(x$values) || all(is.na(x$values$label))) {
    cat("\n(no value labels for this variable)\n")
  }
  if (!is.null(x$crosstab)) {
    cat("\nWith the raw columns it reads (most common first):\n")
    print(as.data.frame(x$crosstab), row.names = FALSE)
  }
  if (!is.null(x$previous)) {
    cat("\nAgainst the same months of the year before:\n")
    print(as.data.frame(x$previous), row.names = FALSE)
  }
  invisible(x)
}
