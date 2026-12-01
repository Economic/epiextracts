# Reading the Census Basic Monthly files from 1994 (replaces
# code/ado/process_rawbasic.ado): the ASCII files, parsed with the NBER
# dictionaries (parse_dictionary(), at the end). Each month is parsed once
# with EVERY dictionary column and cached as parquet, so adding a variable
# never re-parses raw files: recoding reads only the columns it needs from
# the cache (read_raw_year(), R/read/cache.R). The telework supplement
# (2022m10-2024m5) has its own small cache, joined in read_raw_year().

monthname_lut <- tolower(month.abb)

#' Scale a raw fixed-width numeric column by its dictionary-implied decimals.
#'
#' Census stores missing-data codes (-1 not in universe, -2 don't know,
#' -3 refused) as literal negative integers, even in fields whose format
#' implies decimals. Stata's infile turns those into missing in decimal
#' fields (it does not scale -1 to -0.01) and keeps them as-is in integer
#' fields. This reproduces that.
scale_numeric <- function(raw_chr, decimals) {
  x <- suppressWarnings(as.numeric(raw_chr))
  if (decimals == 0) return(x)
  is_sentinel <- !is.na(x) & x < 0
  out <- x / 10^decimals
  out[is_sentinel] <- NA_real_
  out
}

#' Copy of a raw file (unzipped if needed) with NUL bytes replaced by spaces.
#'
#' Some 1994-1997 files have NUL bytes inside records (e.g. 4,286 in
#' jan94pub, in the gecmsa field). readr splits a line at a NUL, creating
#' extra blank rows and losing the rest of the record; Stata's infile reads
#' the record whole and the field as missing. A space gives the same: a
#' blank field, read as missing.
without_nul_bytes <- function(file) {
  is_zip <- grepl("\\.zip$", file)
  member <- if (is_zip) utils::unzip(file, list = TRUE)[1, ]
  con <- if (is_zip) unz(file, member$Name, "rb") else file(file, "rb")
  on.exit(close(con))
  # read exactly the file's size: readBin allocates all of n up front
  bytes <- readBin(con, "raw", n = if (is_zip) member$Length else file.size(file))
  if (!any(bytes == as.raw(0))) return(file)
  bytes[bytes == as.raw(0)] <- charToRaw(" ")
  cleaned <- tempfile(fileext = ".dat")
  writeBin(bytes, cleaned)
  cleaned
}

#' Read fixed-width columns from a file using a parsed dictionary, converting
#' strings (trimmed) and numerics (scaled) per the dictionary.
read_fwf_dictionary <- function(file, dict) {
  positions <- readr::fwf_positions(dict$start, dict$end, col_names = dict$varname)
  # read everything as character first so decimal scaling stays explicit
  data <- readr::read_fwf(without_nul_bytes(file), positions, col_types = readr::cols(.default = readr::col_character()))
  for (i in seq_len(nrow(dict))) {
    v <- dict$varname[i]
    data[[v]] <- if (dict$type[i] == "string") trimws(data[[v]]) else scale_numeric(data[[v]], dict$decimals[i])
  }
  data
}

#' Raw input files for one year (a year_spec, see build_year_spec()): the
#' monthly pub.zips, plus the yearly reweight archive in reweight years; for
#' Unicon years, the monthly basic .dta.zips, plus the separate ORG files of
#' 1979-1983. Tracked as file targets.
raw_zip_paths <- function(spec, config) {
  year <- spec$year
  if (year < census_first_year) return(unicon_zip_paths(spec, config))
  shortyear <- sprintf("%02d", year %% 100)
  zips <- file.path(config$paths$raw_ascii, sprintf("%s%spub.zip", monthname_lut[spec$months], shortyear))
  if (year %in% config$reweight_years) {
    zips <- c(zips, file.path(config$paths$raw_ascii, sprintf("rw%s.zip", shortyear)))
  }
  zips
}

#' Census-2000-based reweights for one month (reweight years only).
#'
#' Reweight zips are yearly archives with one .dat per month, so the member
#' is extracted first. The main dictionaries type qstnum/occurnum as strings
#' and the reweight dictionaries as numeric; both are made strings before
#' joining, as process_rawbasic.ado does with tostring.
read_reweight_month <- function(year, month, config) {
  shortyear <- sprintf("%02d", year %% 100)
  month2d <- sprintf("%02d", month)
  rw_dict <- parse_dictionary(file.path(config$paths$dictionaries, "reweights", sprintf("rw%s%s.dct", shortyear, month2d)))

  exdir <- tempfile()
  dir.create(exdir)
  on.exit(unlink(exdir, recursive = TRUE), add = TRUE)
  rw_dat <- utils::unzip(file.path(config$paths$raw_ascii, sprintf("rw%s.zip", shortyear)),
                         files = sprintf("rw%s%s.dat", shortyear, month2d), exdir = exdir)

  rw_data <- read_fwf_dictionary(rw_dat, rw_dict)
  # numeric ids -> the same string form the main file uses
  rw_data |>
    dplyr::mutate(dplyr::across(c(qstnum, occurnum), ~ as.character(as.integer(round(.x)))))
}

#' Parse one month (all dictionary columns) and merge reweights where they apply.
#'
#' The reweight merge replicates Stata's `merge 1:1 ... assert(2 3); keep if
#' _merge == 3`: every main row must find a reweight row (hard stop if not);
#' reweight-only rows are dropped.
parse_raw_month <- function(year, month, config) {
  shortyear <- sprintf("%02d", year %% 100)
  month_zip <- file.path(config$paths$raw_ascii, sprintf("%s%spub.zip", monthname_lut[month], shortyear))
  dict <- parse_dictionary(file.path(config$paths$dictionaries, paste0(select_dictionary(year, month), ".dct")))
  month_data <- read_fwf_dictionary(month_zip, dict)
  # sanity check from 1998: in 1994-1997 hrmonth has stray values and blank
  # records, which is why year/month come from the file date (as in Stata)
  if (year >= 1998) stopifnot(all(month_data$hrmonth == month))

  if (year %in% config$reweight_years) {
    rw_keys <- c("qstnum", "hryear4", "hrmonth", "occurnum")
    rw_data <- read_reweight_month(year, month, config)
    # keep only reweight columns the main file doesn't already have
    rw_data <- rw_data[, c(rw_keys, setdiff(names(rw_data), names(month_data)))]
    n_before <- nrow(month_data)
    month_data <- dplyr::inner_join(month_data, rw_data, by = rw_keys)
    if (nrow(month_data) < n_before) {
      stop(sprintf("reweight merge: %d of %d rows found no reweight match (%d-%02d)",
                   n_before - nrow(month_data), n_before, year, month))
    }
  }
  month_data
}

#' Parse every month of one year (a year_spec) into the parquet cache;
#' returns the paths.
parse_raw_year <- function(spec, raw_zips, config) {
  out_dir <- file.path(config$paths$cache, "raw")
  fs::dir_create(out_dir)
  if (spec$year < census_first_year) return(cache_unicon_year(spec, raw_zips, out_dir))
  purrr::map_chr(spec$months, ~ {
    out_file <- file.path(out_dir, sprintf("%d_%02d.parquet", spec$year, .x))
    arrow::write_parquet(parse_raw_month(spec$year, .x, config), out_file)
    out_file
  })
}

#' Telework supplement zips on disk (<mon><yy>cpucvr_pub.zip), 2022m10-2024m5.
#' June 2024 on, the basic file carries the telework items.
telework_zip_paths <- function(config) {
  months <- seq(as.Date("2022-10-01"), as.Date("2024-05-01"), by = "month")
  zips <- file.path(config$paths$raw_ascii, sprintf("%s%scpucvr_pub.zip",
                    monthname_lut[as.integer(format(months, "%m"))], format(months, "%y")))
  zips[file.exists(zips)]
}

#' Parse the telework supplement zips into cache/telework/YYYY_MM.parquet.
#' Two layouts: twoct2022 through 2023m11, twdec2023 from 2023m12. The
#' supplement stores a 2-digit year (process_rawbasic.ado adds 2000).
parse_telework <- function(telework_zips, config) {
  out_dir <- file.path(config$paths$cache, "telework")
  fs::dir_create(out_dir)
  purrr::map_chr(telework_zips, ~ {
    date <- as.Date(paste0("01", substr(basename(.x), 1, 5)), "%d%b%y")
    year <- as.integer(format(date, "%Y"))
    month <- as.integer(format(date, "%m"))
    layout <- if (ym(year, month) <= ym(2023, 11)) "twoct2022" else "twdec2023"
    dict <- parse_dictionary(file.path(config$paths$dictionaries, paste0(layout, ".dct")))
    out_file <- file.path(out_dir, sprintf("%d_%02d.parquet", year, month))
    read_fwf_dictionary(.x, dict) |>
      dplyr::mutate(hryear4 = hryear4 + 2000) |>
      arrow::write_parquet(out_file)
    out_file
  })
}

# --- dictionaries -----------------------------------------------------------
# NBER Stata dictionaries (.dct), which code/ado/process_rawbasic.ado read

#' Parse a Stata-style fixed-width dictionary into a tibble of column specs.
#'
#' Generic -- extracts every `_column(...)` line in the file; callers filter
#' down to the columns they need. Every dictionary vintage confirmed to use
#' exactly this one line format (no multi-line entries, no conditionals), so
#' a single regex covers all of them. Width/decimals are derived from the
#' %FORMAT spec (e.g. %15s = 15-char string; %10.4f = 10-char numeric field
#' with 4 implied decimal places), not stated separately.
parse_dictionary <- function(dct_path) {
  lines <- readLines(dct_path, warn = FALSE)
  pat <- "^\\s*_column\\(\\s*(\\d+)\\s*\\)\\s+(str\\d+|byte|int|long|double)\\s+(\\S+)\\s+%(\\d+)(?:\\.(\\d+))?([a-zA-Z])\\s+\"(.*)\"\\s*$"
  m <- stringr::str_match(lines, pat)
  m <- m[!is.na(m[, 1]), , drop = FALSE]

  start    <- as.integer(m[, 2])
  width    <- as.integer(m[, 5])
  decimals <- ifelse(is.na(m[, 6]), 0L, as.integer(m[, 6]))
  fmt      <- m[, 7]

  tibble::tibble(
    varname    = tolower(m[, 4]),
    start      = start,
    end        = start + width - 1L,
    type       = ifelse(fmt %in% c("s", "S"), "string", "numeric"),
    decimals   = decimals,
    stata_type = m[, 3]
  )
}

#' Select the NBER dictionary vintage for a given year/month, replicating
#' process_rawbasic.ado's date-range table (Basic Monthly, 1994 onward).
#'
#' Uses an integer month-index (year*12 + month), not Date arithmetic --
#' as.Date() range boundaries are a real footgun here (e.g. "2021-02-29"
#' silently returns NA since 2021 isn't a leap year, breaking whatever
#' comparison used it). The month-index approach mirrors Stata's own tm()
#' and sidesteps this whole class of calendar bugs.
#'
#' cpsbjun2024's upper bound is left open-ended rather than replicating
#' Stata's hardcoded tm(2026m5) cap -- that cap reads as "as far as tested
#' when written," not a real format boundary confirmed by data. A new
#' vintage row gets added here when Census next changes the raw layout,
#' same as every prior transition.
select_dictionary <- function(year, month) {
  mi <- function(y, m) y * 12L + (m - 1L)
  target <- mi(year, month)

  dictionary_table <- tibble::tribble(
    ~start_mi,    ~end_mi,       ~dict,
    mi(2024, 6),  Inf,            "cpsbjun2024",
    mi(2021, 3),  mi(2024, 5),    "cpsbmar2021",
    mi(2020, 1),  mi(2021, 2),    "cpsbjan2020",
    mi(2017, 1),  mi(2019, 12),   "cpsbjan2017",
    mi(2015, 1),  mi(2016, 12),   "cpsbjan2015",
    mi(2014, 4),  mi(2014, 12),   "cpsbapr2014",
    mi(2014, 1),  mi(2014, 3),    "cpsbjan2014",
    mi(2013, 1),  mi(2013, 12),   "cpsbjan13",
    mi(2012, 5),  mi(2012, 12),   "cpsbmay12",
    mi(2010, 1),  mi(2012, 4),    "cpsbjan10",
    mi(2009, 1),  mi(2009, 12),   "cpsbjan09",
    mi(2007, 1),  mi(2008, 12),   "cpsbjan07",
    mi(2005, 8),  mi(2006, 12),   "cpsbaug05",
    mi(2004, 5),  mi(2005, 7),    "cpsbmay04",
    mi(2003, 1),  mi(2004, 4),    "cpsbjan03",
    mi(1998, 1),  mi(2002, 12),   "cpsbjan98",
    mi(1995, 9),  mi(1997, 12),   "cpsbsep95",
    mi(1995, 6),  mi(1995, 8),    "cpsbjun95",
    mi(1994, 4),  mi(1995, 5),    "cpsbapr94",
    mi(1994, 1),  mi(1994, 3),    "cpsbjan94"
  )

  hit <- dictionary_table[dictionary_table$start_mi <= target & target <= dictionary_table$end_mi, ]
  if (nrow(hit) != 1) {
    stop(sprintf("No unique dictionary vintage for %d-%02d (matched %d rows)", year, month, nrow(hit)))
  }
  hit$dict[[1]]
}
