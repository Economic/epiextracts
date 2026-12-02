# The raw cache across sources: which files a March year reads and caching
# it (either era), and read_raw_year(), which reads cached months of any
# source back for recoding.

# --- March (ASEC) ------------------------------------------------------------
# Unicon .dta for 1962-1997 (format 105, read with foreign; 1988 is the
# bridge file "1988b"), and from 1998 Census's raw ASEC files, parsed in
# R/read/census_march.R as process_rawmarch.ado did (2001 is the expanded
# SCHIP file; 2014 has the redesigned and traditional samples, combined with
# a redesign flag as create_extracts.ado does).
# Census March columns are prefixed m_, Unicon ones u_.

census_march_first_year <- 1998

#' March input files for one year (file targets): the Unicon .dta, or every
#' raw Census file and dictionary the year reads (census_march_files()).
march_zip_paths <- function(year, config) {
  if (year < census_march_first_year) {
    return(file.path(
      config$paths$unicon_march,
      sprintf("unicon_march_%d%s.dta.zip", year, if (year == 1988) "b" else "")
    ))
  }
  census_march_files(year, config)
}

#' Cache one March year as march_YYYY_03.parquet (March of its year, as Stata
#' dates it). Unicon years from their .dta; Census years parsed from the raw
#' files (R/read/census_march.R), columns prefixed m_. `files` are the
#' year's inputs, so the target re-runs when any of them changes.
cache_march_year <- function(year, files, config) {
  out_dir <- file.path(config$paths$cache, "raw")
  fs::dir_create(out_dir)
  data <- if (year < census_march_first_year) {
    read_march_file(files)
  } else {
    d <- parse_census_march_year(year, config)
    rlang::set_names(d, paste0("m_", names(d)))
  }
  out_file <- file.path(out_dir, sprintf("march_%d_03.parquet", year))
  arrow::write_parquet(data, out_file)
  out_file
}

# --- reading the cache ------------------------------------------------------

# columns read_raw_year() adds from the cached file name ([org_|may_]YYYY_MM.parquet):
# year and month come from the file, as in Stata (year(dofm($date))); and
# create_extracts.ado's $earnerinfo (the file has earnings data: Census
# files, Unicon basic files from 1982, the separate ORG files, the May files)
# and $basicfile (a basic monthly file rather than a separate ORG or May file)
file_columns <- c("file_year", "file_month", "earnerinfo", "basicfile")

#' Which cached files are basic months and which separate ORG months.
is_org_file <- function(raw_files) startsWith(basename(raw_files), "org_")

#' Read selected raw columns for one or more months from the parquet cache.
#' Columns a month's dictionary doesn't have (era-specific names like
#' peage/prtage) come back as NA, so recode functions never check column
#' existence.
#'
#' Months with a telework supplement file get its columns joined on the
#' household and person ids (process_rawbasic.ado's merge; supplement-only
#' rows are dropped). 2024m1 has repeated ids in the basic file, which is why
#' Stata merges m:1 there.
read_raw_year <- function(raw_files, columns, telework_files = character(0)) {
  keys <- c("qstnum", "occurnum", "hrmonth", "hryear4")
  # months missing a column get NA for it when stacked
  data <- raw_files |>
    purrr::map(
      ~ {
        month_data <- arrow::read_parquet(.x, col_select = dplyr::any_of(unique(c(columns, keys))))
        supplement <- telework_files[basename(telework_files) == basename(.x)]
        if (length(supplement) == 1) {
          tw_columns <- intersect(
            columns,
            setdiff(names(arrow::open_dataset(supplement)$schema), keys)
          )
          month_data <- dplyr::left_join(
            month_data,
            arrow::read_parquet(supplement, col_select = dplyr::all_of(c(keys, tw_columns))),
            by = keys,
            relationship = "many-to-one"
          )
        }
        # separate ORG and May files carry earnings data; March files don't
        # (create_extracts.ado sets $earnerinfo to 0 for March); none are basic files
        earnings_file <- grepl("^(org|may)_", basename(.x))
        basic_file <- !grepl("^(org|may|march)_", basename(.x))
        date <- as.integer(strsplit(
          sub("^(org|may|march)_", "", sub("\\.parquet$", "", basename(.x))),
          "_"
        )[[1]])
        month_data |>
          dplyr::select(dplyr::any_of(columns)) |>
          dplyr::mutate(
            file_year = date[1],
            file_month = date[2],
            earnerinfo = as.numeric(earnings_file || (basic_file && date[1] >= 1982)),
            basicfile = as.numeric(basic_file)
          )
      }
    ) |>
    dplyr::bind_rows()
  # columns no month of this year has
  for (col in setdiff(columns, names(data))) {
    data[[col]] <- NA_real_
  }
  data
}
