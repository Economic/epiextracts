# Registry pre-check: catches mistakes in the registry files in seconds,
# before a tar_make() would hit them an hour in. Run alone with
# `Rscript scripts/check_registry.R` from r_pilot/; the test suite runs it
# too (tests/testthat/test-registry.R). Complements read_registry(), which
# already stops on unknown variables and missing source rows.

#' Every raw column each source's cached files hold, from the parquet
#' schemas alone (raw_column_months()): one row per source and column. NULL
#' when the cache hasn't been built yet.
cached_source_columns <- function(cache_dir) {
  raw_files <- list.files(file.path(cache_dir, "raw"), pattern = "\\.parquet$", full.names = TRUE)
  if (length(raw_files) == 0) {
    return(NULL)
  }
  telework_files <- list.files(
    file.path(cache_dir, "telework"),
    pattern = "\\.parquet$",
    full.names = TRUE
  )
  raw_column_months(raw_files, telework_files) |>
    dplyr::distinct(source, column)
}

#' Problems in the registry files, one row each: check, variable, source and
#' detail (none when everything is in order). Checks that
#'   - every function named in variable_functions.csv is defined;
#'   - every raw column a function reads is in the cached raw files of a
#'     source that runs it (skipped when `source_columns` is NULL: no cache);
#'   - every variable has a real function (not a placeholder) for at least
#'     one source;
#'   - sample_columns.csv lists exactly the variables exported in March;
#'   - every exported variable has a short description for the website.
registry_precheck <- function(registry, source_columns = NULL, shortdesc_dir) {
  problem <- function(check, variable, source, detail) {
    tibble::tibble(check = check, variable = variable, source = source, detail = detail)
  }
  sources <- registry_sources(registry)

  # functions named in variable_functions.csv but not defined anywhere in R/
  fn_rows <- purrr::map(
    sources,
    ~ tibble::tibble(variable = registry$variable, source = .x, fn = source_fns(registry, .x))
  ) |>
    dplyr::bind_rows()
  undefined <- dplyr::filter(fn_rows, !purrr::map_lgl(fn, exists, mode = "function"))
  problems <- list(problem(
    "function not defined",
    undefined$variable,
    undefined$source,
    undefined$fn
  ))

  # raw columns a function reads that no source using it has. A function
  # shared across sources may read a column only some of them have, in the
  # years they have it (May reuses Basic's Unicon recodes, e.g. u_grdatn
  # from 1992); a misspelt column is in none of them
  if (!is.null(source_columns) && nrow(undefined) == 0) {
    recode_functions <- registry_functions(registry)
    # every raw column a function reads, with the sources it runs for
    reads <- purrr::map(sources, function(src) {
      inputs <- registry_inputs(registry, recode_functions, src)
      fns <- source_fns(registry, src)
      purrr::imap(inputs, function(cols, v) {
        # a column no registry variable produces (or the variable's own name)
        raw <- setdiff(cols[cols == v | !cols %in% registry$variable], c(context_names, file_columns))
        tibble::tibble(variable = v, source = src, fn = fns[registry$variable == v], column = raw)
      }) |>
        dplyr::bind_rows()
    }) |>
      dplyr::bind_rows()
    # columns found in the cached files of any source that runs the function
    found <- reads |>
      dplyr::distinct(fn, source) |>
      dplyr::inner_join(source_columns, by = "source", relationship = "many-to-many") |>
      dplyr::distinct(fn, column)
    unknown <- dplyr::anti_join(reads, found, by = c("fn", "column"))
    problems <- c(
      problems,
      list(problem("raw column in no source", unknown$variable, unknown$source, unknown$column))
    )
  }

  # a variable with only placeholders has no data anywhere: most likely its
  # rows were left out of variable_functions.csv. (A variable can be empty
  # in one sample on purpose: May and March carry Basic columns they have no
  # data for, as the published files do, so only all-empty is flagged.)
  placeholders <- c("unicon_missing", "unicon_blank")
  all_empty <- purrr::map(sources, ~ source_fns(registry, .x) %in% placeholders) |>
    purrr::reduce(`&`)
  problems <- c(
    problems,
    list(problem(
      "no data from any source",
      registry$variable[all_empty],
      NA_character_,
      "no row in variable_functions.csv names a recode function"
    ))
  )

  # March's column order must list every exported March variable, and only those
  march_exported <- registry$variable[registry$export & grepl("march", registry$samples)]
  march_order <- attr(registry, "sample_columns")
  march_order <- march_order$variable[march_order$sample == "march"]
  not_ordered <- setdiff(march_exported, march_order)
  not_exported <- setdiff(march_order, march_exported)
  problems <- c(
    problems,
    list(
      problem(
        "missing from sample_columns.csv",
        not_ordered,
        "census_march",
        "exported in March but has no place in March's column order: add a row"
      ),
      problem(
        "not a March variable",
        not_exported,
        "census_march",
        "listed in sample_columns.csv but not exported in March"
      )
    )
  )

  # the website stops without a short description for every exported variable
  exported <- registry$variable[registry$export]
  no_desc <- exported[!file.exists(file.path(shortdesc_dir, paste0(exported, "_shortdesc.md")))]
  problems <- c(
    problems,
    list(problem(
      "no short description",
      no_desc,
      NA_character_,
      file.path("code/docs/descriptions/shortdesc", paste0(no_desc, "_shortdesc.md"))
    ))
  )

  dplyr::bind_rows(problems)
}
