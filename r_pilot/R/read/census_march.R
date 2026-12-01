# Census ASEC (March) raw files from 1998, converted to one person-level
# table per year (replaces code/ado/process_rawmarch.ado). 1998-2018 are
# hierarchical fixed-width files read with the NBER dictionaries; 2019 on are
# Census's person/family/household CSVs. Census supplements are merged as
# Stata does: revised health insurance, SPM, current coverage, revised
# weights and the 2018 bridge coverage recode.

#' An NBER March dictionary: like parse_dictionary(), but entries may have no
#' label (about 130 per March dictionary, e.g. hrecord), which the Basic
#' parser skips. Kept separate so the Basic raw cache isn't re-parsed.
parse_asec_dictionary <- function(dct_path) {
  lines <- readLines(dct_path, warn = FALSE)
  pat <- "^\\s*_column\\(\\s*(\\d+)\\s*\\)\\s+(str\\d+|byte|int|long|float|double)\\s+(\\S+)\\s+%(\\d+)(?:\\.(\\d+))?([a-zA-Z])(?:\\s+\"(.*)\")?\\s*$"
  m <- stringr::str_match(lines, pat)
  m <- m[!is.na(m[, 1]), , drop = FALSE]
  start <- as.integer(m[, 2])
  tibble::tibble(
    varname    = tolower(m[, 4]),
    start      = start,
    end        = start + as.integer(m[, 5]) - 1L,
    type       = ifelse(m[, 7] %in% c("s", "S"), "string", "numeric"),
    decimals   = ifelse(is.na(m[, 6]), 0L, as.integer(m[, 6])),
    stata_type = m[, 3]
  )
}

#' The NBER do file's carry-down lists: household variables copied to the
#' following lines (`replace v = v[_n-1] if hrecord>1`) and family variables
#' copied to person lines (`... if precord==3`).
asec_carry_lists <- function(do_path) {
  lines <- readLines(do_path, warn = FALSE)
  carried <- function(condition) {
    pat <- sprintf("^\\s*replace\\s+(\\S+)\\s*=\\s*\\S+\\[_n-1\\]\\s+if\\s+%s\\s*$", condition)
    tolower(stringr::str_match(lines, pat)[, 2]) |> stats::na.omit() |> as.character()
  }
  lists <- list(household = carried("hrecord>1"), family = carried("precord==3"))
  # an empty list means the do file is written differently (e.g. `hrecord > 1`):
  # those fields would silently be read from person lines, so stop instead
  empty <- names(lists)[lengths(lists) == 0]
  if (length(empty) > 0) {
    stop(sprintf("%s: no %s fields found (expected `replace v = v[_n-1] if hrecord>1` / `if precord==3` lines)",
                 basename(do_path), paste(empty, collapse = " or ")))
  }
  lists
}

#' Read some lines with a dictionary: numerics scaled by their implied
#' decimals, strings trimmed. Unlike the Basic files, the March files write
#' missing codes in decimal fields as e.g. "-001", which Stata's infile
#' reads as -0.01 (a_hrspay from 2005), so negative values are scaled too.
read_asec_lines <- function(lines, dict) {
  if (nrow(dict) == 0) return(tibble::tibble(.rows = length(lines)))
  tmp <- tempfile(fileext = ".dat")
  on.exit(unlink(tmp))
  writeLines(lines, tmp)
  positions <- readr::fwf_positions(dict$start, dict$end, col_names = dict$varname)
  types <- purrr::map(dict$type, ~ if (.x == "string") readr::col_character() else readr::col_double())
  data <- suppressWarnings(readr::read_fwf(tmp, positions, col_types = do.call(readr::cols, rlang::set_names(types, dict$varname)),
                                           progress = FALSE))
  # numeric fields with implied decimals
  for (i in which(dict$type == "numeric" & dict$decimals > 0)) {
    v <- dict$varname[i]
    data[[v]] <- data[[v]] / 10^dict$decimals[i]
  }
  data
}

#' A hierarchical ASEC file (household, family and person lines, 1998-2018)
#' as one row per person, as the NBER do file leaves it: household fields from
#' the person's household line, family fields from the family line before it,
#' person fields from the person line; hrecord set to 1.
read_asec_hierarchical <- function(file, dict_name, dict_dir) {
  dict <- parse_asec_dictionary(file.path(dict_dir, paste0(dict_name, ".dct")))
  carry <- asec_carry_lists(file.path(dict_dir, paste0(dict_name, ".do")))
  if (length(intersect(carry$household, carry$family)) > 0) stop("variables carried as both household and family fields")

  lines <- readr::read_lines(without_nul_bytes(file), progress = FALSE)
  record <- substr(lines, 1, 1)
  line_no <- seq_along(lines)
  person <- which(record == "3")
  # the line each person's household and family fields come from: the last
  # line where Stata's carry condition is false (hrecord <= 1; precord != 3)
  last_household <- cummax(ifelse(record == "1", line_no, 0L))[person]
  last_family <- cummax(ifelse(record != "3", line_no, 0L))[person]
  if (any(last_household == 0 | last_family == 0)) stop("person lines before any household/family line in ", basename(file))

  # each layout read only from the lines it applies to (unique lines once)
  read_from <- function(rows, vars) {
    lines_used <- unique(rows)
    d <- read_asec_lines(lines[lines_used], dict[dict$varname %in% vars, ])
    d[match(rows, lines_used), , drop = FALSE]
  }
  person_vars <- setdiff(dict$varname, c(carry$household, carry$family))
  data <- dplyr::bind_cols(
    read_from(person, person_vars),
    read_from(last_household, carry$household),
    read_from(last_family, carry$family)
  )
  data$hrecord <- 1
  data[, dict$varname]
}

#' A flat fixed-width file (one line per person), e.g. current coverage.
read_asec_flat <- function(file, dict_name, dict_dir) {
  dict <- parse_asec_dictionary(file.path(dict_dir, paste0(dict_name, ".dct")))
  read_asec_lines(readr::read_lines(without_nul_bytes(file), progress = FALSE), dict)
}

#' Stata's `merge` keeping the master's values where both tables have a
#' column (no update): the using table's other columns are added. `assert`
#' requires every row to match both ways (1:1, m:1 for many = TRUE).
stata_merge <- function(master, using, by, many = FALSE, label = "") {
  using <- using[, c(by, setdiff(names(using), names(master)))]
  if (anyDuplicated(using[, by])) stop("merge ", label, ": using keys not unique")
  if (!many && anyDuplicated(master[, by])) stop("merge ", label, ": master keys not unique")
  out <- dplyr::left_join(master, using, by = by)
  # assert(3): every master row matched, every using row used
  m_keys <- do.call(paste, master[, by]); u_keys <- do.call(paste, using[, by])
  if (!all(m_keys %in% u_keys) || !all(u_keys %in% m_keys)) stop("merge ", label, ": unmatched rows")
  out
}

#' Stata's `destring _all`: a string column becomes numeric when every
#' non-blank value is a number; blanks become missing.
destring_all <- function(data) {
  dplyr::mutate(data, dplyr::across(dplyr::where(is.character), ~ {
    x <- trimws(.x)
    x[x == ""] <- NA
    n <- suppressWarnings(as.numeric(x))
    if (all(is.na(x) | !is.na(n))) n else .x
  }))
}

#' A Census .dta supplement as a plain table, names lowercased.
read_supplement_dta <- function(path) {
  d <- haven::read_dta(path) |> 
    haven::zap_labels() |> 
    haven::zap_formats() |> 
    haven::zap_label()
  rlang::set_names(d, tolower(names(d)))
}

#' Sort as Stata's merge leaves the data: by the key, keeping the current
#' order within ties (Stata's own order within ties is arbitrary).
sort_by_keys <- function(data, keys) {
  data[do.call(order, c(unname(as.list(data[keys])), method = "radix")), ]
}

#' Revised health insurance (merge_revhi in process_rawmarch.ado).
#' 1997-2004: June 2007 household flags (allempl, allpriv), m:1 on h_seq.
#' 2000-2010: September 2011 revised person recodes overwrite the originals
#' (merge update replace), which are kept as *_orig for hicovly1/hicovly2.
merge_revised_hi <- function(data, year, raw_dir) {
  shortyear <- sprintf("%02d", year %% 100)
  if (year >= 1997 && year <= 2004) {
    flags <- 
      destring_all(
        read_supplement_dta(
          file.path(
            raw_dir, 
            sprintf("hi_pu_xtrct%s.dta", shortyear)
          )
        )
      )
    data <- 
      stata_merge(
        data, 
        flags, 
        "h_seq", 
        many = TRUE, label = "revised hi flags") |> 
      sort_by_keys("h_seq")
  }
  if (year >= 2000 && year <= 2010) {
    # keep the as-published recodes (clonevar adds them at the end)
    for (v in c("cov_hi", "mcaid", "mcare", "champ")) data[[paste0(v, "_orig")]] <- data[[v]]
    rev <- 
      destring_all(
        read_supplement_dta(
          file.path(
            raw_dir, 
            sprintf("hlthins_sy%d_rev.dta", year)
          )
        )
      )
    keys <- c("ph_seq", "pppos")
    if (anyDuplicated(rev[, keys])) stop("revised hi: keys not unique")
    m <- 
      match(
        do.call(paste, data[keys]), 
        do.call(paste, rev[keys])
      )
    if (anyNA(m) || length(unique(m)) != nrow(rev)) stop("revised hi: unmatched rows")
    for (v in setdiff(names(rev), keys)) {
      new <- rev[[v]][m]
      if (v %in% names(data)) {
        # update replace: the revised value wherever it isn't missing
        has <- if (is.character(new)) !is.na(new) & new != "" else !is.na(new)
        data[[v]][has] <- new[has]
      } else {
        data[[v]] <- new
      }
    }
    data <- sort_by_keys(data, keys)
  }
  data
}

#' Person weights re-estimated with updated population controls, as
#' marsupwt_rev (merge_revwgt): 2010-2011 from IPUMS's 2010-based ASECWT,
#' 2020, 2021 and 2025 from Census replicate weight files (pwwgt0, 2 implied
#' decimals in marsupwt's units). The record order is kept.
merge_revised_weights <- function(data, year, raw_dir) {
  rev <- if (year %in% c(2010, 2011)) {
    readr::read_csv(file.path(raw_dir, "asec_2010base_weights_2010_2011.csv"), show_col_types = FALSE, progress = FALSE) |>
      dplyr::filter(year == !!year) |>
      # import delimited stores decimals as float
      dplyr::transmute(h_seq, pppos, marsupwt_rev = float_round(marsupwt_rev))
  } else {
    file <- if (year == 2025) "CPS_ASEC_ASCII_REPWGT_2025_V2025.ZIP" else sprintf("CPS_ASEC_ASCII_REPWGT_%d_2020BASE.zip", year)
    readr::read_fwf(file.path(raw_dir, file), readr::fwf_positions(c(1, 1450, 1455), c(9, 1454, 1456), c("pwwgt0", "h_seq", "pppos")),
                    col_types = "ddd", progress = FALSE) |>
      dplyr::transmute(h_seq, pppos, marsupwt_rev = pwwgt0 / 100)
  }
  stata_merge(data, rev, c("h_seq", "pppos"), label = "revised weights")
}

#' The 2018 bridge file's coverage recode (cov, as cov_bridge) for the
#' processing-change series (hicovly5): matched on peridnum, unmatched
#' production records kept, bridge-only records dropped; Stata's merge leaves
#' the file sorted by peridnum.
merge_bridge_coverage <- function(data, raw_dir) {
  exdir <- tempfile(); dir.create(exdir); on.exit(unlink(exdir, recursive = TRUE))
  csv <- utils::unzip(file.path(raw_dir, "asec2018_bridge_csv.zip"), files = "pppub18.csv", exdir = exdir)
  bridge <- readr::read_csv(csv, col_select = c(PERIDNUM, COV), col_types = "cd", progress = FALSE)
  names(bridge) <- c("peridnum", "cov_bridge")
  if (anyDuplicated(bridge$peridnum)) stop("bridge: peridnum not unique")
  data$cov_bridge <- bridge$cov_bridge[match(data$peridnum, bridge$peridnum)]
  sort_by_keys(data, "peridnum")
}

#' Raw files for one Census March year (1998+), as process_censusmarch
#' reads them. variant: "main", "schip" (2001's expanded SCHIP file, the one
#' the extracts use) or "traditional" (2014's traditional sample).
census_march_inputs <- function(year, variant = "main") {
  shortyear <- sprintf("%02d", year %% 100)
  if (year >= 2019) return(list(csv = sprintf("asecpub%scsv.zip", shortyear)))
  dict <- if (year <= 2012) paste0("cpsmar", shortyear) else paste0("cpsmar", year)
  archive <- dplyr::case_when(
    year <= 2002 ~ sprintf("mar%ssupp.zip", shortyear),
    year %in% 2003:2004 ~ sprintf("asec%d.zip", year),
    year == 2007 ~ "asec2007_pubuse_tax2.zip",
    year == 2014 ~ "asec2014_pubuse_3x8_rerun_v2.zip",
    year == 2016 ~ "asec2016_pubuse_v3.zip",
    .default = sprintf("asec%d_pubuse.zip", year)
  )
  currcov <- if (year >= 2014) list(file = sprintf("asec%s_currcov_extract.dat", shortyear), dict = sprintf("asec%d_currcov", year))
  spm <- if (year >= 2010) sprintf("spmresearch%d.dta", year - 1)
  if (variant == "schip") archive <- "chip2001pub.zip"
  if (variant == "traditional") {
    dict <- "cpsmar2014t"
    archive <- "asec2014_pubuse_tax_fix_5x8_2017.zip"
    currcov <- list(file = "asec14_currcov_extract_trad.dat", dict = "asec2014_currcov_trad")
    spm <- "spmresearch2013_trad.dta"
  }
  list(dict = dict, archive = archive, currcov = currcov, spm = spm)
}

#' One Census March year (1998-2018) from the raw files, as
#' process_censusmarch builds cpsmarch_YYYY.dta: the hierarchical file, then
#' revised health insurance (not for 2014's traditional sample), SPM and
#' current coverage, revised weights and the 2018 bridge recode.
parse_census_march_fixed <- function(year, variant, raw_dir, dict_dir) {
  inputs <- census_march_inputs(year, variant)
  data <- read_asec_hierarchical(file.path(raw_dir, inputs$archive), inputs$dict, dict_dir)
  # 2001's regular file is not used; its SCHIP file gets both revisions
  if (variant != "traditional" && year >= 1997 && year <= 2010) data <- merge_revised_hi(data, year, raw_dir)
  if (!is.null(inputs$spm)) {
    spm <- read_supplement_dta(file.path(raw_dir, inputs$spm))
    data <- stata_merge(data, spm, c("h_seq", "pppos"), label = "SPM") |> sort_by_keys(c("h_seq", "pppos"))
  }
  if (!is.null(inputs$currcov)) {
    currcov <- read_asec_flat(file.path(raw_dir, inputs$currcov$file), inputs$currcov$dict, dict_dir)
    data <- stata_merge(data, currcov, c("h_seq", "ppposold"), label = "current coverage") |> sort_by_keys(c("h_seq", "ppposold"))
  }
  if (year %in% c(2010, 2011)) data <- merge_revised_weights(data, year, raw_dir)
  if (year == 2018) data <- merge_bridge_coverage(data, raw_dir)
  data
}

#' Stata's `import delimited` of a Census CSV: names lowercased; a column is
#' numeric when every non-blank value is a number, stored as float when any
#' value has decimals (Stata's default); otherwise string. string_first
#' keeps the first column a string (`stringcols(1)`).
read_census_csv <- function(path, string_first = FALSE) {
  data <- readr::read_csv(path, col_types = readr::cols(.default = readr::col_character()), na = character(), progress = FALSE)
  names(data) <- tolower(names(data))
  for (i in if (string_first) seq_along(data)[-1] else seq_along(data)) {
    x <- data[[i]]
    x[x == ""] <- NA
    n <- suppressWarnings(as.numeric(x))
    if (all(is.na(x) | !is.na(n))) data[[i]] <- if (any(n != round(n), na.rm = TRUE)) float_round(n) else n
  }
  data
}

#' One Census March year from 2019, as process_censusmarch builds it from
#' the CSVs: persons joined to their families (joinby on household and
#' family position) and households (keeping matched records), then the
#' revised weights in 2020, 2021 and 2025. The join keys stay as id/id2.
parse_census_march_csv <- function(year, raw_dir) {
  shortyear <- sprintf("%02d", year %% 100)
  zip <- file.path(raw_dir, census_march_inputs(year)$csv)
  members <- utils::unzip(zip, list = TRUE)$Name
  exdir <- tempfile(); dir.create(exdir); on.exit(unlink(exdir, recursive = TRUE))
  extract <- function(name) utils::unzip(zip, files = members[basename(members) == name], exdir = exdir, junkpaths = TRUE)

  persons <- read_census_csv(extract(sprintf("pppub%s.csv", shortyear)), string_first = TRUE)
  persons$id <- persons$ph_seq
  persons$id2 <- persons$phf_seq
  families <- read_census_csv(extract(sprintf("ffpub%s.csv", shortyear)))
  families$id <- families$fh_seq
  families$id2 <- families$ffpos
  households <- read_census_csv(extract(sprintf("hhpub%s.csv", shortyear)), string_first = TRUE)
  households$id <- households$h_seq

  # joinby: every person-family pair on id/id2 (master's values where both have a column)
  data <- dplyr::inner_join(persons, families[, c("id", "id2", setdiff(names(families), names(persons)))],
                            by = c("id", "id2"), relationship = "many-to-many")
  # merge m:1 on the household, keeping matched records
  households <- households[, c("id", setdiff(names(households), names(data)))]
  if (anyDuplicated(households$id)) stop("households: id not unique")
  data <- dplyr::inner_join(data, households, by = "id") |> sort_by_keys(c("id", "id2"))
  if (year %in% c(2020, 2021, 2025)) data <- merge_revised_weights(data, year, raw_dir)
  data
}

#' Every raw file one Census March year reads (tracked as file targets, so a
#' changed file or dictionary re-parses only its year).
census_march_files <- function(year, config) {
  raw <- config$paths$census_march
  dicts <- config$paths$dictionaries
  shortyear <- sprintf("%02d", year %% 100)
  variants <- if (year == 2001) "schip" else if (year == 2014) c("main", "traditional") else "main"
  files <- purrr::map(variants, function(v) {
    i <- census_march_inputs(year, v)
    if (!is.null(i$csv)) return(file.path(raw, i$csv))
    c(file.path(raw, i$archive), file.path(dicts, paste0(i$dict, c(".dct", ".do"))),
      if (!is.null(i$spm)) file.path(raw, i$spm),
      if (!is.null(i$currcov)) c(file.path(raw, i$currcov$file), file.path(dicts, paste0(i$currcov$dict, c(".dct", ".do")))))
  }) |> unlist()
  if (year >= 1997 && year <= 2004) files <- c(files, file.path(raw, sprintf("hi_pu_xtrct%s.dta", shortyear)))
  if (year >= 2000 && year <= 2010) files <- c(files, file.path(raw, sprintf("hlthins_sy%d_rev.dta", year)))
  if (year %in% c(2010, 2011)) files <- c(files, file.path(raw, "asec_2010base_weights_2010_2011.csv"))
  if (year %in% c(2020, 2021)) files <- c(files, file.path(raw, sprintf("CPS_ASEC_ASCII_REPWGT_%d_2020BASE.zip", year)))
  if (year == 2025) files <- c(files, file.path(raw, "CPS_ASEC_ASCII_REPWGT_2025_V2025.ZIP"))
  if (year == 2018) files <- c(files, file.path(raw, "asec2018_bridge_csv.zip"))
  unique(files)
}

#' One Census March year from the raw files, as the cpsmarch_YYYY.dta files
#' process_rawmarch.ado wrote: 2001 from the expanded SCHIP file; 2014's
#' redesigned and traditional samples stacked (redesigned first) with
#' redesign 1/0.
parse_census_march_year <- function(year, config) {
  raw <- config$paths$census_march
  dicts <- config$paths$dictionaries
  if (year >= 2019) return(parse_census_march_csv(year, raw))
  if (year == 2014) {
    return(dplyr::bind_rows(
      dplyr::mutate(parse_census_march_fixed(year, "main", raw, dicts), redesign = 1),
      dplyr::mutate(parse_census_march_fixed(year, "traditional", raw, dicts), redesign = 0)
    ))
  }
  parse_census_march_fixed(year, if (year == 2001) "schip" else "main", raw, dicts)
}
