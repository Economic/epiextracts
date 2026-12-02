# May supplement, 1973-1981: one Unicon file per year, its own recode
# functions (source unicon_may) and the wage stage. Stata compresses May
# after the wage stage, so nothing stays uncompressed in its .dta files.
# Reads from other files: extract_context (inputs.R).

may_targets <- tar_assign({
  may_years <- may_config$may_years |>
    tar_target(format = "rds")

  may_zip <- may_zip_path(may_years, may_config) |>
    tar_target(pattern = map(may_years), format = "file")

  may_raw <- cache_may_year(may_zip, may_config) |>
    tar_target(pattern = map(may_zip), format = "file")

  may_extract <- build_may_year(
    may_raw,
    recode_registry,
    may_recode_functions(),
    extract_context
  ) |>
    tar_target(pattern = map(may_raw))

  # unstamped files in cache/files/ (release.R stamps them)
  may_feather <- label_extract(
    may_extract,
    files_registry,
    value_labels,
    "may",
    data_label("may", unstamped_version)
  ) |>
    write_extract("may", content_dir, annual_spec(may_years)) |>
    tar_target(pattern = map(may_extract, may_years), format = "file")

  may_dta <- label_extract(
    may_extract,
    files_registry,
    value_labels,
    "may",
    data_label("may", unstamped_version)
  ) |>
    write_extract(
      "may",
      content_dir,
      annual_spec(may_years),
      "dta",
      integer_vars = files_registry$variable[files_registry$stata_type == "integer"]
    ) |>
    tar_target(pattern = map(may_extract, may_years), format = "file")
})
