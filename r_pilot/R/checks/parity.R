# Parity check: compare the R extracts against the published Stata extracts.
# Run on demand with scripts/check_parity.R (make parity), against the
# unstamped files the main pipeline writes to cache/files/; it isn't part of
# tar_make(). It compares only the 12 newest months (parity_check_files()):
# earlier months were verified in full before (the user, 2026-12-10: the
# historic data isn't worth the time and memory each release). Values are checked per variable with
# registry tolerances; labels, column order and the dataset label against
# the published metadata. parity_gate() fails if anything doesn't match,
# except documented exceptions (parity_exceptions.csv), which are reported
# but allowed. Retired with the Stata pipeline at cutover.

#' File names of one year and sample's extract: the annual file, or one per
#' month for a partial year (as write_extract() names them); none for ORG
#' before 1979.
extract_file_names <- function(spec, sample, ext) {
  # ORG starts in 1979
  if (sample == "org" && spec$year < 1979) {
    return(character(0))
  }
  # a partial year is released as monthly files
  if (spec$partial) {
    return(sprintf("epi_cps%s_%d_%d.%s", sample, spec$year, spec$months, ext))
  }
  sprintf("epi_cps%s_%d.%s", sample, spec$year, ext)
}

#' The main pipeline's unstamped .feather file(s) for one year and sample
#' (cache/files/). Stops if one is missing: the main pipeline builds them.
content_file_paths <- function(spec, sample, content_dir) {
  paths <- file.path(content_dir, extract_file_names(spec, sample, "feather"))
  # a missing file means the main pipeline hasn't built this year yet
  missing <- paths[!file.exists(paths)]
  if (length(missing) > 0) {
    stop(
      "not built yet (run tar_make() for the main pipeline first): ",
      paste(basename(missing), collapse = ", "),
      call. = FALSE
    )
  }
  paths
}

#' Published Stata extract(s) for one year and sample: the annual file, or
#' the monthly files for a partial year (spec: see build_year_spec()).
reference_dta_path <- function(spec, sample, config) {
  file.path(config$paths$reference, sample, "epi", extract_file_names(spec, sample, "dta"))
}

#' Stata's index until cutover: CPI-U-RS from the CSV, projected with CBO's
#' CPI-U levels (`cbo_cpi_u`, the numbers in create_extracts.ado). Used only
#' to rebuild Stata's wage limits for parity.
cpi_u_rs_annual_fun <- function(cpi_file, projection_file) {
  readr::read_csv(cpi_file, show_col_types = FALSE) |>
    dplyr::transmute(year = as.integer(year), price_index = cpiurs_extended) |>
    project_cpi_fun(projection_file)
}

#' The wage limits both pipelines agree on, per year: the higher lower limit
#' and the lower upper limit. The parity gate sets aside wages outside them,
#' since only one pipeline trims those (until cutover).
shared_wage_bounds <- function(wage_bounds, reference_bounds) {
  dplyr::inner_join(wage_bounds, reference_bounds, by = "year", suffix = c("", "_ref")) |>
    dplyr::transmute(
      year,
      lower = pmax(wage_lower, wage_lower_ref),
      upper = pmin(wage_upper, wage_upper_ref)
    )
}

#' Cache one year's published values as parquet (labels dropped), so the
#' large .dta files are read once rather than on every recode change.
cache_reference_year <- function(dta_paths, cache_dir) {
  if (length(dta_paths) == 0) {
    return(character(0))
  }
  out_dir <- file.path(cache_dir, "reference")
  fs::dir_create(out_dir)
  # monthly files of a partial year go into one parquet named for the year
  out_file <- file.path(
    out_dir,
    sub("^(epi_cps[a-z]+_[0-9]{4}).*$", "\\1.parquet", basename(dta_paths[1]))
  )
  dta_paths |>
    purrr::map(~ haven::read_dta(.x) |> haven::zap_labels() |> haven::zap_formats()) |>
    dplyr::bind_rows() |>
    arrow::write_parquet(out_file)
  out_file
}

#' Published metadata: column order, variable labels, value labels, data label.
#' Labels and names come byte for byte from the file header
#' (read_dta_metadata(); haven trims trailing spaces from variable labels);
#' value labels from haven, read as UTF-8 (the files hold UTF-8 text).
reference_metadata <- function(dta_paths) {
  if (length(dta_paths) == 0) {
    return(NULL)
  }
  # monthly files of a partial year share one layout; the first stands for all
  header <- haven::read_dta(dta_paths[1], n_max = 0, encoding = "UTF-8")
  raw <- read_dta_metadata(dta_paths[1])
  value_labels <- names(header) |>
    purrr::map(
      ~ {
        labels <- attr(header[[.x]], "labels")
        if (is.null(labels)) {
          return(NULL)
        }
        tibble::tibble(variable = .x, value = unname(as.numeric(labels)), label = names(labels))
      }
    ) |>
    dplyr::bind_rows()
  list(
    columns = raw$variables$variable,
    var_labels = stats::setNames(raw$variables$label, raw$variables$variable),
    value_labels = value_labels,
    data_label = raw$data_label
  )
}

#' Known differences from the published extracts (parity_exceptions.csv):
#' variable, sample, months (from/to, e.g. 2022m10) and why. Rows in those
#' months are reported separately and don't fail the gate. Variable "(rows)":
#' rows in only one of the two files in those months (a universe change).
read_parity_exceptions <- function(exceptions_file) {
  to_ym <- function(x) {
    purrr::map_dbl(
      x,
      ~ {
        d <- as.numeric(strsplit(.x, "m")[[1]])
        ym(d[1], d[2])
      }
    )
  }
  readr::read_csv(exceptions_file, col_types = "ccccc") |>
    dplyr::mutate(from = to_ym(from), to = to_ym(to))
}

#' Intended metadata differences from the published extracts
#' (parity_metadata_exceptions.csv: sample, variable, check, reason; a blank
#' sample means every sample), e.g. a corrected value label. Their metadata
#' mismatches are still in reports/parity_metadata.csv but don't fail the gate.
#' Check "new column": a variable R exports that the published files lack.
read_parity_metadata_exceptions <- function(exceptions_file) {
  exceptions <- readr::read_csv(exceptions_file, col_types = "cccc", na = "")
  dplyr::bind_rows(
    dplyr::filter(exceptions, !is.na(sample)),
    purrr::map(
      c("basic", "org", "may", "march"),
      ~ dplyr::mutate(dplyr::filter(exceptions, is.na(sample)), sample = .x)
    )
  )
}

#' Compare one year's values: rows matched on the join keys, then every
#' exported column with its registry tolerance. Columns with tolerance 0
#' must also be whole numbers in R (they are byte/int/long in Stata); string
#' columns must be equal.
#'
#' Reads the released .feather files (r_files: one per year, or one per month
#' of a partial year) and the cached published year a batch of columns at a
#' time, so memory stays at the keys plus one batch from each side (about
#' 1 GB) rather than two whole years.
#'
#' wage_bounds (optional): per-year `lower`/`upper` limits both pipelines
#' trim wages within (shared_wage_bounds()); wage and wageotc values outside
#' them, on either side, are counted as excepted, since the two pipelines
#' use different price indexes until cutover.
compare_values_year <- function(
  r_files,
  reference_parquet,
  registry,
  sample,
  exceptions,
  batch_size = 20,
  wage_bounds = NULL,
  months = NULL
) {
  # years without the sample (ORG before 1979)
  if (length(r_files) == 0 && length(reference_parquet) == 0) {
    return(tibble::tibble())
  }
  # only the rows of `months` (NULL: every month). Files are read whole and
  # in order (not through arrow::open_dataset(), whose scans can return rows
  # in a different order each time: compare_values() lines columns up by
  # row position), then filtered here; one batch of columns is small
  keep_months <- function(d, cols) {
    if (is.null(months)) {
      return(d)
    }
    d[d$month %in% months, cols]
  }
  read_cols <- function(cols) {
    if (is.null(months)) cols else union(cols, "month")
  }
  # one or more columns from each side, as plain vectors (labels dropped)
  read_r <- function(cols) {
    purrr::map(r_files, ~ arrow::read_feather(.x, col_select = dplyr::all_of(read_cols(cols)))) |>
      dplyr::bind_rows() |>
      haven::zap_labels() |>
      keep_months(cols)
  }
  read_reference <- function(cols) {
    arrow::read_parquet(reference_parquet, col_select = dplyr::all_of(read_cols(cols))) |>
      keep_months(cols)
  }
  compare_values(
    read_r,
    read_reference,
    names(arrow::open_dataset(reference_parquet)$schema),
    registry,
    sample,
    exceptions,
    batch_size,
    wage_bounds
  )
}

#' The value comparison behind compare_values_year() and the release
#' comparison: read_r/read_reference return the requested columns (as plain
#' vectors) from each side; reference_columns lists what the reference has.
compare_values <- function(
  read_r,
  read_reference,
  reference_columns,
  registry,
  sample,
  exceptions,
  batch_size = 20,
  wage_bounds = NULL
) {
  columns <- export_columns(registry, sample)
  keys <- sample_join_keys(sample)

  # match rows once on the keys; row positions then line up every column
  r_keys <- dplyr::mutate(read_r(keys), .r = dplyr::row_number())
  s_keys <- dplyr::mutate(read_reference(keys), .s = dplyr::row_number())
  matched <- dplyr::inner_join(r_keys, s_keys, by = keys)
  # rows in only one file: those in a "(rows)" exception window (a universe
  # change, e.g. ORG 1994-1997 Armed Forces members) are counted apart
  row_windows <- exceptions[exceptions$variable == "(rows)" & exceptions$sample == sample, ]
  in_row_window <- function(d) {
    date <- ym(d$year, d$month)
    purrr::reduce(
      purrr::map2(row_windows$from, row_windows$to, ~ date >= .x & date <= .y),
      `|`,
      .init = rep(FALSE, nrow(d))
    )
  }
  only_r <- !r_keys$.r %in% matched$.r
  only_stata <- !s_keys$.s %in% matched$.s
  n_only_r <- sum(only_r & !in_row_window(r_keys))
  n_only_stata <- sum(only_stata & !in_row_window(s_keys))
  n_only_excepted <- sum(only_r) + sum(only_stata) - n_only_r - n_only_stata
  n_r_rows <- nrow(r_keys)
  n_stata_rows <- nrow(s_keys)
  date <- ym(matched$year, matched$month)
  # each row's shared wage limits (NULL: no wage-limit exception)
  limits <- if (is.null(wage_bounds)) {
    NULL
  } else {
    wage_bounds[match(matched$year, wage_bounds$year), c("lower", "upper")]
  }
  rm(r_keys, s_keys)

  # keys match by construction; compare everything else, a batch of columns at a time
  compare_column <- function(v, r_col, s_col) {
    tol <- registry$tolerance[registry$variable == v]
    # rows in a documented exception window are counted apart
    windows <- exceptions[exceptions$variable == v & exceptions$sample == sample, ]
    excepted <- purrr::reduce(
      purrr::map2(windows$from, windows$to, ~ date >= .x & date <= .y),
      `|`,
      .init = rep(FALSE, length(date))
    )
    # wages one pipeline trims and the other may not: outside the shared limits on either side
    if (!is.null(limits) && v %in% c("wage", "wageotc")) {
      outside <- function(x) (x < limits$lower | x > limits$upper) %in% TRUE
      excepted <- excepted | outside(r_col) | outside(s_col)
    }
    missingness <- is.na(r_col) != is.na(s_col)
    both <- !is.na(r_col) & !is.na(s_col)
    differs <- if (is.character(r_col)) both & r_col != s_col else both & abs(r_col - s_col) > tol
    not_whole <- if (tol == 0 && is.numeric(r_col)) {
      both & r_col != round(r_col)
    } else {
      rep(FALSE, length(both))
    }
    tibble::tibble(
      variable = v,
      in_reference = TRUE,
      n_compared = sum(!excepted),
      n_missingness_mismatch = sum(missingness & !excepted),
      n_value_mismatch = sum(differs & !excepted),
      n_not_whole = sum(not_whole & !excepted),
      n_excepted = sum(excepted),
      n_excepted_mismatch = sum((missingness | differs) & excepted)
    )
  }
  to_compare <- setdiff(columns, keys)
  missing_from_reference <- setdiff(to_compare, reference_columns)
  in_both <- intersect(to_compare, reference_columns)
  report <- split(in_both, ceiling(seq_along(in_both) / batch_size)) |>
    purrr::map(function(batch) {
      r_batch <- read_r(batch)
      s_batch <- read_reference(batch)
      purrr::map(batch, ~ compare_column(.x, r_batch[[.x]][matched$.r], s_batch[[.x]][matched$.s]))
    }) |>
    purrr::list_flatten() |>
    c(purrr::map(missing_from_reference, ~ tibble::tibble(variable = .x, in_reference = FALSE))) |>
    dplyr::bind_rows()

  dplyr::mutate(
    report,
    sample = sample,
    year = unique(matched$year),
    n_r_rows = n_r_rows,
    n_stata_rows = n_stata_rows,
    n_only_r = n_only_r,
    n_only_stata = n_only_stata,
    n_only_excepted = n_only_excepted,
    .before = 1
  )
}

#' Compare the extract's metadata spec (registry labels, value_labels.csv,
#' column order, data label) with one year's published metadata.
compare_metadata_year <- function(reference_meta, registry, value_labels, sample, year, label) {
  if (is.null(reference_meta)) {
    return(tibble::tibble())
  }
  columns <- export_columns(registry, sample, year)
  in_reference <- columns[columns %in% reference_meta$columns]
  value_labels <- sample_value_labels(value_labels, sample, year)

  # value labels as "value=label" strings, so sets can be compared
  label_set <- function(d, v) {
    rows <- d[d$variable == v, ]
    paste(sort(paste0(rows$value, "=", rows$label)), collapse = "; ")
  }

  checks <- dplyr::bind_rows(
    tibble::tibble(
      check = "variable label",
      variable = in_reference,
      published = unname(reference_meta$var_labels[in_reference]),
      r = unname(sample_labels(registry, sample)[in_reference])
    ),
    tibble::tibble(
      check = "value labels",
      variable = in_reference,
      published = purrr::map_chr(in_reference, ~ label_set(reference_meta$value_labels, .x)),
      r = purrr::map_chr(in_reference, ~ label_set(value_labels, .x))
    ),
    tibble::tibble(
      check = "column order",
      variable = "(all)",
      # R's columns must appear in the same relative order as published
      published = paste(intersect(reference_meta$columns, in_reference), collapse = " "),
      r = paste(in_reference, collapse = " ")
    ),
    tibble::tibble(
      check = "data label",
      variable = "(dataset)",
      # versions differ between builds; compare the rest of the label
      published = sub("Version .*$", "Version", reference_meta$data_label),
      r = sub("Version .*$", "Version", label)
    )
  )
  dplyr::mutate(checks, sample = sample, year = year, ok = published == r, .before = 1)
}

#' Stop the build if any value or metadata check failed (apart from the
#' intended metadata changes in `metadata_exceptions`); otherwise return a
#' one-row-per-variable summary.
parity_gate <- function(value_report, metadata_report, metadata_exceptions = NULL) {
  value_failures <- value_report |>
    dplyr::filter(
      !in_reference |
        n_only_r > 0 |
        n_only_stata > 0 |
        n_missingness_mismatch > 0 |
        n_value_mismatch > 0 |
        n_not_whole > 0
    )
  # columns R adds on purpose (check "new column" in the metadata
  # exceptions) aren't in the published files, which isn't a failure
  if (!is.null(metadata_exceptions)) {
    new_columns <- dplyr::filter(metadata_exceptions, check == "new column")
    value_failures <- dplyr::filter(
      value_failures,
      in_reference | !paste(sample, variable) %in% paste(new_columns$sample, new_columns$variable)
    )
  }
  metadata_failures <- dplyr::filter(metadata_report, !ok)
  # intended metadata changes (e.g. corrected labels) don't fail the gate
  if (!is.null(metadata_exceptions) && nrow(metadata_failures) > 0) {
    metadata_failures <- dplyr::anti_join(
      metadata_failures,
      metadata_exceptions,
      by = c("sample", "variable", "check")
    )
  }

  if (nrow(value_failures) > 0 || nrow(metadata_failures) > 0) {
    # one line per failing variable, with the years it fails in
    year_span <- function(year) paste(min(year), max(year), sep = "-")
    print_rows <- function(d) paste(utils::capture.output(print(as.data.frame(d))), collapse = "\n")
    value_summary <- if (nrow(value_failures) > 0) {
      dplyr::summarise(
        value_failures,
        years = year_span(year),
        mismatches = sum(n_missingness_mismatch + n_value_mismatch + n_not_whole, na.rm = TRUE),
        .by = c(sample, variable)
      )
    }
    metadata_summary <- if (nrow(metadata_failures) > 0) {
      dplyr::summarise(metadata_failures, years = year_span(year), .by = c(sample, check, variable))
    }
    stop(
      "parity gate failed (details in reports/parity_*.csv)\n",
      if (!is.null(value_summary)) paste0("values:\n", print_rows(value_summary), "\n"),
      if (!is.null(metadata_summary)) paste0("metadata:\n", print_rows(metadata_summary)),
      call. = FALSE
    )
  }
  dplyr::summarise(
    value_report,
    years = dplyr::n_distinct(year),
    rows_compared = sum(n_compared),
    excepted_mismatches = sum(n_excepted_mismatch),
    .by = c(sample, variable)
  )
}

# --- the files a release check compares (2026-12-07) -------------------------

#' What a release's parity check compares: the 12 newest months, through
#' the latest month of data. Basic and ORG: each year with months in that
#' window, and those months; March: the latest March year if its March is in
#' the window; May: nothing (it ends in 1981). `extra` (sample, year) adds
#' whole years asked for on the command line. `sample_years` gives each
#' sample's years (named list); asked years outside a sample's range are
#' left out. One row per sample-year: `months` (a list column, NULL = every
#' month of the file) and why it's compared.
parity_check_files <- function(release, latest_march, sample_years, extra = NULL) {
  # the window: the latest month and the 11 before it
  last <- ym(release$latest_year, release$latest_month)
  window <- seq(last - 11, last)
  window_year <- (window - 1) %/% 12
  window_month <- (window - 1) %% 12 + 1
  # Basic and ORG: the window's months, by year
  monthly <- tibble::tibble(year = as.integer(window_year), month = as.integer(window_month)) |>
    dplyr::summarise(months = list(month), .by = year) |>
    dplyr::cross_join(tibble::tibble(sample = c("basic", "org"))) |>
    dplyr::mutate(why = "last 12 months")
  # March: the latest March file if its March is in the window
  march <- if (ym(latest_march, 3) %in% window) {
    tibble::tibble(sample = "march", year = as.integer(latest_march), months = list(NULL), why = "last 12 months")
  }
  asked <- if (!is.null(extra) && nrow(extra) > 0) {
    dplyr::mutate(extra, year = as.integer(year), months = list(NULL), why = "asked")
  }
  dplyr::bind_rows(monthly, march, asked) |>
    dplyr::filter(purrr::map2_lgl(sample, year, ~ .y %in% sample_years[[.x]])) |>
    # a year both in the window and asked for is compared in full, once
    dplyr::arrange(why != "asked") |>
    dplyr::distinct(sample, year, .keep_all = TRUE) |>
    dplyr::select(sample, year, months, why) |>
    dplyr::arrange(match(sample, c("basic", "org", "may", "march")), year)
}

#' Stata code (code/variables/, code/ado/) changed since `commit` (the last
#' accepted release, checks/release_manifest.csv): this checkout's files
#' (uncommitted edits too), new files, and commits on master the release
#' didn't have. A warning, not a failure: the parity check compares only
#' recent years, and a Stata change could reach earlier ones. `run_git`
#' runs git and returns its output (replaced in tests).
stata_code_changes <- function(commit, repo_dir = "..", run_git = NULL) {
  run_git <- run_git %||%
    function(args) {
      suppressWarnings(system2("git", c("-C", repo_dir, args), stdout = TRUE, stderr = FALSE))
    }
  dirs <- c("code/variables", "code/ado")
  c(
    run_git(c("diff", "--name-only", commit, "--", dirs)),
    run_git(c("ls-files", "--others", "--exclude-standard", "--", dirs)),
    run_git(c("log", "--format=master: %h %s", paste0(commit, "..master"), "--", dirs))
  ) |>
    unique()
}

#' Compare one sample-year with the published file: values (column by
#' column, with the exceptions and wage limits in `ctx`) and metadata
#' (labels, column order, data label). The published year is read once into
#' a temporary parquet file under `ctx$tmp_dir`. Returns list(values,
#' metadata).
parity_compare_year <- function(sample, year, ctx, months = NULL) {
  # the year's files: monthly ones for a partial Basic/ORG year
  config <- ctx$configs[[sample]]
  spec <- switch(
    sample,
    basic = ,
    org = build_year_spec(year, config, ctx$release),
    may = annual_spec(year),
    march = annual_spec(year, 3)
  )
  r_files <- content_file_paths(spec, sample, ctx$content_dir)
  dta_files <- reference_dta_path(spec, sample, config)

  # values, from a temporary copy of the published year
  reference_parquet <- cache_reference_year(dta_files, ctx$tmp_dir)
  values <- compare_values_year(
    r_files,
    reference_parquet,
    ctx$parity_registry,
    sample,
    dplyr::filter(ctx$exceptions, sample == !!sample),
    wage_bounds = if (sample != "march") ctx$wage_bounds,
    months = months
  )
  unlink(reference_parquet)

  # metadata, from the published header
  metadata <- compare_metadata_year(
    reference_metadata(dta_files),
    ctx$files_registry,
    ctx$value_labels,
    sample,
    year,
    data_label(sample, ctx$version)
  )
  list(values = values, metadata = metadata)
}
