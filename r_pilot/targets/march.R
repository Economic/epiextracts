# March (ASEC), 1962 to latestmarch: Unicon .dta files to 1997, raw Census
# files from 1998 (R/read/census_march.R), sources unicon_march/census_march, no wage stage.
# Reads from other files: recode_context (inputs.R).

march_targets <- tar_assign({
  march_years <- seq(march_config$march_first_year, latest_march) |>
    tar_target(format = "rds")

  march_zips <- march_zip_paths(march_years, march_config) |>
    tar_target(pattern = map(march_years), format = "file")

  march_raw <- cache_march_year(march_years, march_zips, march_config) |>
    tar_target(pattern = map(march_years, march_zips), format = "file")

  march_extract <- build_march_year(
    march_raw,
    recode_registry,
    march_recode_functions(),
    recode_context
  ) |>
    tar_target(pattern = map(march_raw))

  # unstamped files in cache/files/ (release.R stamps them)
  march_feather <- label_extract(
    march_extract,
    files_registry,
    value_labels,
    "march",
    data_label("march", unstamped_version)
  ) |>
    write_extract("march", content_dir, annual_spec(march_years, 3)) |>
    tar_target(pattern = map(march_extract, march_years), format = "file")

  march_dta <- label_extract(
    march_extract,
    files_registry,
    value_labels,
    "march",
    data_label("march", unstamped_version)
  ) |>
    write_extract(
      "march",
      content_dir,
      annual_spec(march_years, 3),
      "dta",
      integer_vars = files_registry$variable[files_registry$stata_type == "integer"]
    ) |>
    tar_target(pattern = map(march_extract, march_years), format = "file")
})
