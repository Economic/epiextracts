# Reading the Unicon files: Basic and ORG 1976-1993, May 1973-1981 and
# March 1962-1997. They are already Stata .dta; each is cached as parquet
# with its columns prefixed u_, so Unicon names (age, hhwgt, famwgt, ...)
# never clash with the variables computed from them.

# --- Basic and ORG (1976-1993) -----------------------------------------------
# One file per month; Basic from 1976, and separate ORG files for 1979-1983
# (ORG is part of the basic files from 1984; the basic files carry earnings
# data from 1982).

#' Unicon zips for one year: monthly basic files, plus the separate ORG files
#' in 1979-1983.
unicon_zip_paths <- function(spec, config) {
  basic <- file.path(
    config$paths$unicon_basic,
    sprintf("unicon_basic_%d_%d.dta.zip", spec$year, spec$months)
  )
  org <- if (spec$year >= 1979 && spec$year <= 1983) {
    file.path(config$paths$unicon_org, sprintf("unicon_org_%d_%d.dta.zip", spec$year, spec$months))
  }
  c(basic, org)
}

#' One Unicon month as a plain table: labels and formats dropped, columns
#' prefixed u_.
read_unicon_month <- function(zip) {
  exdir <- tempfile()
  dir.create(exdir)
  on.exit(unlink(exdir, recursive = TRUE))
  data <- haven::read_dta(utils::unzip(zip, exdir = exdir)) |>
    haven::zap_labels() |>
    haven::zap_formats() |>
    haven::zap_label()
  rlang::set_names(data, paste0("u_", names(data)))
}

#' Cache one Unicon year: YYYY_MM.parquet for basic months, org_YYYY_MM.parquet
#' for the separate ORG files; returns the paths.
cache_unicon_year <- function(spec, raw_zips, out_dir) {
  purrr::map_chr(
    raw_zips,
    ~ {
      parts <- regmatches(
        basename(.x),
        regexec("unicon_(basic|org)_([0-9]{4})_([0-9]+)\\.dta\\.zip", basename(.x))
      )[[1]]
      prefix <- if (parts[2] == "org") "org_" else ""
      out_file <- file.path(
        out_dir,
        sprintf("%s%s_%02d.parquet", prefix, parts[3], as.integer(parts[4]))
      )
      arrow::write_parquet(read_unicon_month(.x), out_file)
      out_file
    }
  )
}

# --- May (1973-1981) --------------------------------------------------------
# One file per year, cached as May of its year.

#' One May supplement file (Unicon, one per year) as a plain table with u_
#' columns. These are old Stata format 105, which haven can't read, so
#' foreign::read.dta reads them.
read_may_file <- function(zip) {
  exdir <- tempfile()
  dir.create(exdir)
  on.exit(unlink(exdir, recursive = TRUE))
  data <- foreign::read.dta(
    utils::unzip(zip, exdir = exdir),
    convert.factors = FALSE,
    convert.underscore = FALSE
  )
  attributes(data)[setdiff(names(attributes(data)), c("names", "row.names", "class"))] <- NULL
  tibble::as_tibble(rlang::set_names(data, paste0("u_", names(data))))
}

#' The May file for one year (a file target).
may_zip_path <- function(year, config) {
  file.path(config$paths$unicon_may, sprintf("unicon_may_%d.dta.zip", year))
}

#' Cache one May file as may_YYYY_05.parquet (May of its year, as Stata dates it).
cache_may_year <- function(zip, config) {
  out_dir <- file.path(config$paths$cache, "raw")
  fs::dir_create(out_dir)
  year <- as.integer(sub("^unicon_may_([0-9]{4})\\.dta\\.zip$", "\\1", basename(zip)))
  out_file <- file.path(out_dir, sprintf("may_%d_05.parquet", year))
  arrow::write_parquet(read_may_file(zip), out_file)
  out_file
}

# --- March (1962-1997) ------------------------------------------------------
# One file per year (format 105, read with foreign; 1988 is the bridge file
# "1988b"), cached by cache_march_year() (R/read/cache.R).

#' One Unicon March file as a plain table, columns prefixed u_.
read_march_file <- function(zip) {
  exdir <- tempfile()
  dir.create(exdir)
  on.exit(unlink(exdir, recursive = TRUE))
  path <- utils::unzip(zip, exdir = exdir)
  data <- foreign::read.dta(path, convert.factors = FALSE, convert.underscore = FALSE)
  attributes(data)[setdiff(names(attributes(data)), c("names", "row.names", "class"))] <- NULL
  tibble::as_tibble(rlang::set_names(data, paste0("u_", names(data))))
}
