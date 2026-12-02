# Basic Monthly and ORG: Unicon .dta files 1976-1993 (separate ORG files
# 1979-1983), raw Census files from 1994, through the latest month in
# config/release.yml. Parsed once into cache/raw/, recoded per year, then the
# wage stage on each sample's own table, then the unstamped files.
# Reads from other files: recode_context, extract_context (inputs.R).

basic_targets <- tar_assign({
  years <- pipeline_years(basic_config, release_month) |>
    tar_target(format = "rds")

  # per year: its months, whether it's partial, its trailing-window months.
  # Recomputed every release, but only the latest year's value changes.
  year_spec <- build_year_spec(years, basic_config, release_month) |>
    tar_target(pattern = map(years), iteration = "list", format = "rds")

  raw_zips <- raw_zip_paths(year_spec, basic_config) |>
    tar_target(pattern = map(year_spec), format = "file")

  # every column of every month, parsed once into cache/raw/; recoding reads
  # only the columns it needs, so adding variables never re-parses raw files
  raw_parquet <- parse_raw_year(year_spec, raw_zips, basic_config) |>
    tar_target(pattern = map(year_spec, raw_zips), format = "file")

  telework_zips <- telework_zip_paths(basic_config) |>
    tar_target(format = "file")

  # telework supplement, 2022m10-2024m5: its own cache, joined when reading raw months
  telework_parquet <- parse_telework(telework_zips, basic_config) |>
    tar_target(format = "file")

  basic_year <- recode_basic_year(
    raw_parquet,
    recode_registry,
    basic_recode_functions(),
    recode_context
  ) |>
    tar_target(pattern = map(raw_parquet))

  # a partial year's trailing window: the previous year's months, recoded.
  # Empty for full years, so only the partial year depends on other years' raw files.
  trailing_basic <- recode_trailing_window(
    year_spec,
    raw_parquet,
    recode_registry,
    basic_recode_functions(),
    recode_context
  ) |>
    tar_target(pattern = map(year_spec))

  # the wage adjustments run on each sample's own table, as adjust_wages.do does;
  # the year's raw files hold the separate ORG files of 1979-1983
  basic_extract <- build_extract_year(
    basic_year,
    trailing_basic,
    raw_parquet,
    recode_registry,
    basic_recode_functions(),
    extract_context,
    "basic"
  ) |>
    tar_target(pattern = map(basic_year, trailing_basic, raw_parquet))

  org_extract <- build_extract_year(
    basic_year,
    trailing_basic,
    raw_parquet,
    recode_registry,
    basic_recode_functions(),
    extract_context,
    "org"
  ) |>
    tar_target(pattern = map(basic_year, trailing_basic, raw_parquet))

  # one file per year; one per month for a partial year. Written unstamped
  # to cache/files/, only when a year's data change (release.R stamps them)
  basic_feather <- label_extract(
    basic_extract,
    files_registry,
    value_labels,
    "basic",
    data_label("basic", unstamped_version)
  ) |>
    write_extract("basic", content_dir, year_spec) |>
    tar_target(pattern = map(basic_extract, year_spec), format = "file")

  org_feather <- label_extract(
    org_extract,
    files_registry,
    value_labels,
    "org",
    data_label("org", unstamped_version)
  ) |>
    write_extract("org", content_dir, year_spec) |>
    tar_target(pattern = map(org_extract, year_spec), format = "file")

  # Stata .dta (format 117, as saveold version(13) writes): storage types,
  # labels as in the Stata-made files (notes are added when stamping). The wages-stage variables
  # stay float, as they're created after Stata's compress (R/write/dta.R).
  basic_dta <- label_extract(
    basic_extract,
    files_registry,
    value_labels,
    "basic",
    data_label("basic", unstamped_version)
  ) |>
    write_extract(
      "basic",
      content_dir,
      year_spec,
      "dta",
      uncompressed = files_registry$variable[files_registry$stage == "wages"],
      integer_vars = files_registry$variable[files_registry$stata_type == "integer"]
    ) |>
    tar_target(pattern = map(basic_extract, year_spec), format = "file")

  org_dta <- label_extract(
    org_extract,
    files_registry,
    value_labels,
    "org",
    data_label("org", unstamped_version)
  ) |>
    write_extract(
      "org",
      content_dir,
      year_spec,
      "dta",
      uncompressed = files_registry$variable[files_registry$stage == "wages"],
      integer_vars = files_registry$variable[files_registry$stata_type == "integer"]
    ) |>
    tar_target(pattern = map(org_extract, year_spec), format = "file")
})
