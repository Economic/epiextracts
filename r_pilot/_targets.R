source("./packages.R")
lapply(list.files("./R", full.names = TRUE), source)

# the packages that shape the output must match renv.lock, or nothing runs
check_package_versions("renv.lock", c("realtalk", "arrow", "dplyr", "haven", "readr", "targets", "assertr"))

## CONFIGURATION
# Stable settings (paths, first year, skipped months): ../config/pipeline.yml.
# The latest month (../config/release.yml) only reaches targets through
# `years` and `year_spec`, so a new release rebuilds just the current year
# (see R/config.R). The version reaches them through release_version.
pipeline_config_file <- "../config/pipeline.yml"
config <- read_pipeline_config(pipeline_config_file)
# each sample's targets see only their own settings (see sample_config())
basic_config <- sample_config(config, "basic")
may_config <- sample_config(config, "may")
march_config <- sample_config(config, "march")
release_month <- read_release_month("../config/release.yml")
latest_march <- read_latest_march("../config/release.yml")
worker_settings <- read_worker_settings(pipeline_config_file)
output_dir <- read_output_dir(pipeline_config_file)
# unstamped release files (R/stamp.R), written only when a year's data change
content_dir <- file.path(config$paths$cache, "files")
docs_dir <- read_output_dir(pipeline_config_file, "docs_dir")

# variable registry: what to compute and export (see R/registry.R)
registry <- read_registry("variables.csv")
# each kind of step gets only the registry columns it reads, so editing a
# label or tolerance doesn't rerun the recodes (registry_slice())
recode_registry <- registry_slice(registry, "recode")
files_registry <- registry_slice(registry, "files")
parity_registry <- registry_slice(registry, "parity")
# each sample's recode functions, as a function the commands call: targets
# tracks every recode function and the helpers they call, and an edit reruns
# only the samples that use it (recode_function_set())
basic_recode_functions <- recode_function_set(registry, c("census_basic", "unicon_basic"))
may_recode_functions <- recode_function_set(registry, "unicon_may")
march_recode_functions <- recode_function_set(registry, c("unicon_march", "census_march"))
value_labels <- readr::read_csv("value_labels.csv", col_types = "cdc", trim_ws = FALSE)

# cap each worker's memory as it starts, so a runaway worker errors out
# instead of exhausting the shared server
worker_arguments <- c("--no-save", "--no-restore", "-e", worker_memory_limit(worker_settings$worker_memory_gb))

tar_option_set(
  format = "parquet",
  controller = crew::crew_controller_group(
    crew::crew_controller_local(
      name = "main",
      workers = worker_settings$workers,
      # a fresh worker process per target: memory left over from earlier
      # targets would otherwise build up against the cap
      tasks_max = worker_settings$worker_tasks_max,
      r_arguments = worker_arguments
    ),
    # one worker for the small docs branches, reused across many of them
    # (docs_resources below). Those targets run gc() first: R doesn't free a
    # dropped extract's memory-mapped storage on its own, so without it the
    # worker's virtual memory reached 14.7 GB of its 16 GB cap by the second
    # Basic year (failed on 2017, 2026-11-23); with it, 10.4 GB throughout
    crew::crew_controller_local(
      name = "docs",
      workers = 1,
      tasks_max = worker_settings$docs_worker_tasks_max,
      r_arguments = worker_arguments
    )
  ),
  resources = tar_resources(crew = tar_resources_crew(controller = "main"))
)
docs_resources <- tar_resources(crew = tar_resources_crew(controller = "docs"))

tar_assign({
  ###############
  # INPUT FILES #
  ###############
  release_file = "../config/release.yml" |>
    tar_file()

  # only the version reaches the files: other release.yml edits rebuild nothing
  release_version = read_release_version(release_file) |>
    tar_target(format = "rds")

  # Stata's price index (CPI-U-RS): only to rebuild Stata's wage limits for
  # the parity gate, until cutover
  cpi_file = file.path(basic_config$paths$suppdata, "cpiurs_extended.csv") |>
    tar_file()

  cpi_projection_file = "../config/cpi_projection.yml" |>
    tar_file()

  geocodes_file = file.path(basic_config$paths$suppdata, "state_geocodes.csv") |>
    tar_file()

  mocc10_file = "crosswalks/mocc10.csv" |>
    tar_file()

  parity_exceptions_file = "parity_exceptions.csv" |>
    tar_file()

  # intended metadata differences (corrected labels), allowed by the gate
  parity_metadata_exceptions_file = "parity_metadata_exceptions.csv" |>
    tar_file()

  # hand-written caveats for the variable notes (R/notes.R)
  caveats_file = "variable_caveats.csv" |>
    tar_file()

  telework_zips = telework_zip_paths(basic_config) |>
    tar_target(format = "file")

  years = pipeline_years(basic_config, release_month) |>
    tar_target(format = "rds")

  # per year: its months, whether it's partial, its trailing-window months.
  # Recomputed every release, but only the latest year's value changes.
  year_spec = build_year_spec(years, basic_config, release_month) |>
    tar_target(pattern = map(years), iteration = "list", format = "rds")

  raw_zips = raw_zip_paths(year_spec, basic_config) |>
    tar_target(pattern = map(year_spec), format = "file")

  reference_basic_dta = reference_dta_path(year_spec, "basic", basic_config) |>
    tar_target(pattern = map(year_spec), format = "file")

  reference_org_dta = reference_dta_path(year_spec, "org", basic_config) |>
    tar_target(pattern = map(year_spec), format = "file")

  ###################
  # PROCESS RAW DATA #
  ###################
  # every column of every month, parsed once into cache/raw/; recoding reads
  # only the columns it needs, so adding variables never re-parses raw files
  raw_parquet = parse_raw_year(year_spec, raw_zips, basic_config) |>
    tar_target(pattern = map(year_spec, raw_zips), format = "file")

  # telework supplement, 2022m10-2024m5: its own cache, joined when reading raw months
  telework_parquet = parse_telework(telework_zips, basic_config) |>
    tar_target(format = "file")

  state_geocodes = build_state_geocodes(geocodes_file) |>
    tar_target()

  mocc10_crosswalk = read_mocc10_crosswalk(mocc10_file) |>
    tar_target()

  # chained CPI-U (extended) from the realtalk package, plus the CBO
  # projection for the current year (R/cpi.R). Package data isn't a file
  # targets can watch, so this always reruns (instantly); the wage stage
  # reruns only when the values change, e.g. after renv::update("realtalk")
  cpi = cpi_annual_fun(cpi_projection_file) |>
    tar_target(cue = tar_cue(mode = "always"))

  # stops the build if a year with wages (Basic/ORG, May) has no price index
  wage_bounds = build_wage_bounds(cpi, c(years, may_years)) |>
    tar_target()

  # Stata's limits (CPI-U-RS) and the range both pipelines trim within: the
  # parity gate sets aside wages outside it (until cutover)
  reference_wage_bounds = build_wage_bounds(cpi_u_rs_annual_fun(cpi_file, cpi_projection_file)) |>
    tar_target()

  parity_wage_bounds = shared_wage_bounds(wage_bounds, reference_wage_bounds) |>
    tar_target()

  recode_context = list(
      reweight_years = basic_config$reweight_years,
      state_geocodes = state_geocodes,
      mocc10_crosswalk = mocc10_crosswalk,
      telework_files = telework_parquet
    ) |>
    tar_target(format = "rds")

  # the wage stage also needs the wage limits; kept apart from recode_context
  # so a price-index update reruns only the wage stage, not every recode
  extract_context = c(recode_context, list(wage_bounds = wage_bounds)) |>
    tar_target(format = "rds")

  basic_year = recode_basic_year(raw_parquet, recode_registry, basic_recode_functions(), recode_context) |>
    tar_target(pattern = map(raw_parquet))

  # a partial year's trailing window: the previous year's months, recoded.
  # Empty for full years, so only the partial year depends on other years' raw files.
  trailing_basic = recode_trailing_window(year_spec, raw_parquet, recode_registry, basic_recode_functions(), recode_context) |>
    tar_target(pattern = map(year_spec))

  # the wage adjustments run on each sample's own table, as adjust_wages.do does;
  # the year's raw files hold the separate ORG files of 1979-1983
  basic_extract = build_extract_year(basic_year, trailing_basic, raw_parquet, recode_registry, basic_recode_functions(), extract_context, "basic") |>
    tar_target(pattern = map(basic_year, trailing_basic, raw_parquet))

  org_extract = build_extract_year(basic_year, trailing_basic, raw_parquet, recode_registry, basic_recode_functions(), extract_context, "org") |>
    tar_target(pattern = map(basic_year, trailing_basic, raw_parquet))

  ##########
  # PARITY #
  ##########
  reference_basic_parquet = cache_reference_year(reference_basic_dta, basic_config$paths$cache) |>
    tar_target(pattern = map(reference_basic_dta), format = "file")

  reference_org_parquet = cache_reference_year(reference_org_dta, basic_config$paths$cache) |>
    tar_target(pattern = map(reference_org_dta), format = "file")

  reference_basic_meta = reference_metadata(reference_basic_dta) |>
    tar_target(pattern = map(reference_basic_dta), iteration = "list", format = "rds")

  reference_org_meta = reference_metadata(reference_org_dta) |>
    tar_target(pattern = map(reference_org_dta), iteration = "list", format = "rds")

  parity_exceptions = read_parity_exceptions(parity_exceptions_file) |>
    tar_target()

  # each sample's exceptions: an edit for one sample reruns only its comparisons
  parity_exceptions_basic = dplyr::filter(parity_exceptions, sample == "basic") |>
    tar_target()

  parity_exceptions_org = dplyr::filter(parity_exceptions, sample == "org") |>
    tar_target()

  parity_exceptions_may = dplyr::filter(parity_exceptions, sample == "may") |>
    tar_target()

  parity_exceptions_march = dplyr::filter(parity_exceptions, sample == "march") |>
    tar_target()

  # compares the released .feather files column by column (low memory)
  parity_basic_values = compare_values_year(basic_feather, reference_basic_parquet, parity_registry, "basic", parity_exceptions_basic,
                                          wage_bounds = parity_wage_bounds) |>
    tar_target(pattern = map(basic_feather, reference_basic_parquet))

  parity_org_values = compare_values_year(org_feather, reference_org_parquet, parity_registry, "org", parity_exceptions_org,
                                          wage_bounds = parity_wage_bounds) |>
    tar_target(pattern = map(org_feather, reference_org_parquet))

  parity_basic_metadata = compare_metadata_year(reference_basic_meta, files_registry, value_labels, "basic",
                                                years, data_label("basic", release_version)) |>
    tar_target(pattern = map(reference_basic_meta, years))

  parity_org_metadata = compare_metadata_year(reference_org_meta, files_registry, value_labels, "org",
                                              years, data_label("org", release_version)) |>
    tar_target(pattern = map(reference_org_meta, years))

  parity_values_csv = create_csv(dplyr::bind_rows(parity_basic_values, parity_org_values, parity_may_values, parity_march_values),
                                 file.path(basic_config$paths$reports, "parity_values.csv")) |>
    tar_file()

  parity_metadata_csv = create_csv(dplyr::bind_rows(parity_basic_metadata, parity_org_metadata, parity_may_metadata, parity_march_metadata),
                                   file.path(basic_config$paths$reports, "parity_metadata.csv")) |>
    tar_file()

  # fails the build on any mismatch; runs after both reports are written
  parity_summary = parity_gate(
      dplyr::bind_rows(parity_basic_values, parity_org_values, parity_may_values, parity_march_values),
      dplyr::bind_rows(parity_basic_metadata, parity_org_metadata, parity_may_metadata, parity_march_metadata),
      read_parity_metadata_exceptions(parity_metadata_exceptions_file)
    ) |>
    tar_target()

  #################
  # FINAL RELEASE #
  #################
  # one file per year; one per month for a partial year. The file targets
  # write unstamped files to cache/files/ (only when a year's data change);
  # *_release copies them to output_dir with the release version (R/stamp.R),
  # so a new release restamps every file in minutes and reruns no parity
  # the variables' notes, written into the .dta files when stamping: sources
  # from the recode functions and the raw files' columns, availability from
  # the summaries, and the caveats (R/notes.R)
  raw_columns_by_month = raw_column_months(c(raw_parquet, may_raw, march_raw), telework_parquet) |>
    tar_target()

  availability_for_notes = notes_availability(month_summaries, docs_overrides_file) |>
    tar_target()

  variable_notes = build_variable_notes(recode_registry,
                                        list(basic = basic_recode_functions(), org = basic_recode_functions(),
                                             may = may_recode_functions(), march = march_recode_functions()),
                                        raw_columns_by_month, month_summaries, availability_for_notes, caveats_file) |>
    tar_target()

  basic_feather = label_extract(basic_extract, files_registry, value_labels, "basic", data_label("basic", unstamped_version)) |>
    write_extract("basic", content_dir, year_spec) |>
    tar_target(pattern = map(basic_extract, year_spec), format = "file")

  org_feather = label_extract(org_extract, files_registry, value_labels, "org", data_label("org", unstamped_version)) |>
    write_extract("org", content_dir, year_spec) |>
    tar_target(pattern = map(org_extract, year_spec), format = "file")

  # Stata .dta (format 117, as saveold version(13) writes): storage types,
  # labels as in the Stata-made files (notes are added when stamping). The wages-stage variables
  # stay float, as they're created after Stata's compress (R/dta.R).
  basic_dta = label_extract(basic_extract, files_registry, value_labels, "basic", data_label("basic", unstamped_version)) |>
    write_extract("basic", content_dir, year_spec, "dta",
                  uncompressed = files_registry$variable[files_registry$stage == "wages"],
                  integer_vars = files_registry$variable[files_registry$stata_type == "integer"]) |>
    tar_target(pattern = map(basic_extract, year_spec), format = "file")

  org_dta = label_extract(org_extract, files_registry, value_labels, "org", data_label("org", unstamped_version)) |>
    write_extract("org", content_dir, year_spec, "dta",
                  uncompressed = files_registry$variable[files_registry$stage == "wages"],
                  integer_vars = files_registry$variable[files_registry$stata_type == "integer"]) |>
    tar_target(pattern = map(org_extract, year_spec), format = "file")

  basic_release = stamp_release_files(c(basic_feather, basic_dta), output_dir, data_label("basic", release_version),
                                    notes_for(variable_notes, "basic")) |>
    tar_target(format = "file")

  org_release = stamp_release_files(c(org_feather, org_dta), output_dir, data_label("org", release_version),
                                    notes_for(variable_notes, "org")) |>
    tar_target(format = "file")

  #######
  # MAY #
  #######
  # May supplement, 1973-1981: one Unicon file per year, its own functions
  # (source unicon_may), the wage stage, and its own parity checks. Stata
  # compresses May after the wage stage, so nothing stays uncompressed
  may_years = may_config$may_years |>
    tar_target(format = "rds")

  may_zip = may_zip_path(may_years, may_config) |>
    tar_target(pattern = map(may_years), format = "file")

  may_raw = cache_may_year(may_zip, may_config) |>
    tar_target(pattern = map(may_zip), format = "file")

  may_extract = build_may_year(may_raw, recode_registry, may_recode_functions(), extract_context) |>
    tar_target(pattern = map(may_raw))

  may_feather = label_extract(may_extract, files_registry, value_labels, "may", data_label("may", unstamped_version)) |>
    write_extract("may", content_dir, annual_spec(may_years)) |>
    tar_target(pattern = map(may_extract, may_years), format = "file")

  may_dta = label_extract(may_extract, files_registry, value_labels, "may", data_label("may", unstamped_version)) |>
    write_extract("may", content_dir, annual_spec(may_years), "dta",
                  integer_vars = files_registry$variable[files_registry$stata_type == "integer"]) |>
    tar_target(pattern = map(may_extract, may_years), format = "file")

  may_release = stamp_release_files(c(may_feather, may_dta), output_dir, data_label("may", release_version),
                                    notes_for(variable_notes, "may")) |>
    tar_target(format = "file")

  reference_may_dta = reference_dta_path(annual_spec(may_years), "may", may_config) |>
    tar_target(pattern = map(may_years), format = "file")

  reference_may_parquet = cache_reference_year(reference_may_dta, may_config$paths$cache) |>
    tar_target(pattern = map(reference_may_dta), format = "file")

  reference_may_meta = reference_metadata(reference_may_dta) |>
    tar_target(pattern = map(reference_may_dta), iteration = "list", format = "rds")

  parity_may_values = compare_values_year(may_feather, reference_may_parquet, parity_registry, "may", parity_exceptions_may,
                                          wage_bounds = parity_wage_bounds) |>
    tar_target(pattern = map(may_feather, reference_may_parquet))

  parity_may_metadata = compare_metadata_year(reference_may_meta, files_registry, value_labels, "may",
                                              may_years, data_label("may", release_version)) |>
    tar_target(pattern = map(reference_may_meta, may_years))

  #########
  # MARCH #
  #########
  # March (ASEC), 1962 to latestmarch: Unicon .dta to 1997, Census raw files
  # from 1998 (R/asec.R), sources unicon_march/census_march, no wage stage
  march_years = seq(march_config$march_first_year, latest_march) |>
    tar_target(format = "rds")

  march_zips = march_zip_paths(march_years, march_config) |>
    tar_target(pattern = map(march_years), format = "file")

  march_raw = cache_march_year(march_years, march_zips, march_config) |>
    tar_target(pattern = map(march_years, march_zips), format = "file")

  march_extract = build_march_year(march_raw, recode_registry, march_recode_functions(), recode_context) |>
    tar_target(pattern = map(march_raw))

  march_feather = label_extract(march_extract, files_registry, value_labels, "march", data_label("march", unstamped_version)) |>
    write_extract("march", content_dir, annual_spec(march_years, 3)) |>
    tar_target(pattern = map(march_extract, march_years), format = "file")

  march_dta = label_extract(march_extract, files_registry, value_labels, "march", data_label("march", unstamped_version)) |>
    write_extract("march", content_dir, annual_spec(march_years, 3), "dta",
                  integer_vars = files_registry$variable[files_registry$stata_type == "integer"]) |>
    tar_target(pattern = map(march_extract, march_years), format = "file")

  march_release = stamp_release_files(c(march_feather, march_dta), output_dir, data_label("march", release_version),
                                    notes_for(variable_notes, "march")) |>
    tar_target(format = "file")

  reference_march_dta = reference_dta_path(annual_spec(march_years, 3), "march", march_config) |>
    tar_target(pattern = map(march_years), format = "file")

  reference_march_parquet = cache_reference_year(reference_march_dta, march_config$paths$cache) |>
    tar_target(pattern = map(reference_march_dta), format = "file")

  reference_march_meta = reference_metadata(reference_march_dta) |>
    tar_target(pattern = map(reference_march_dta), iteration = "list", format = "rds")

  parity_march_values = compare_values_year(march_feather, reference_march_parquet, parity_registry, "march", parity_exceptions_march) |>
    tar_target(pattern = map(march_feather, reference_march_parquet))

  parity_march_metadata = compare_metadata_year(reference_march_meta, files_registry, value_labels, "march",
                                                march_years, data_label("march", release_version)) |>
    tar_target(pattern = map(reference_march_meta, march_years))

  ########
  # DOCS #
  ########
  # metadata for the Quarto site (website/, R/docs.R): availability from the
  # per-year summaries below, so a release recomputes only the latest year;
  # the site renders separately (make docs)
  # rules across variables (checks/value_rules.csv), counted row by row as
  # each year is summarised; editing the rules reruns every summary
  value_rules_file = "checks/value_rules.csv" |>
    tar_file()

  value_rules = readr::read_csv(value_rules_file, col_types = "cccc", na = "") |>
    tar_target()

  # per-year summaries of each extract (R/summaries.R), which the docs and
  # the validation gates read: per variable and month (rows, missing, min,
  # max, mean, fractions), per variable and year (distinct values and their
  # counts), per month (duplicated identifiers, rule breaks), state-county pairs
  year_summary_basic = summarise_year(basic_extract, "basic", value_rules) |>
    tar_target(pattern = map(basic_extract), format = "rds", resources = docs_resources, garbage_collection = TRUE)

  year_summary_org = summarise_year(org_extract, "org", value_rules) |>
    tar_target(pattern = map(org_extract), format = "rds", resources = docs_resources, garbage_collection = TRUE)

  year_summary_may = summarise_year(may_extract, "may", value_rules) |>
    tar_target(pattern = map(may_extract), format = "rds", resources = docs_resources, garbage_collection = TRUE)

  year_summary_march = summarise_year(march_extract, "march", value_rules) |>
    tar_target(pattern = map(march_extract), format = "rds", resources = docs_resources, garbage_collection = TRUE)

  # every sample-year's summaries, then one table of each kind
  year_summaries = dplyr::bind_rows(year_summary_basic, year_summary_org, year_summary_may, year_summary_march) |>
    tar_target(format = "rds")

  month_summaries = summary_table(year_summaries, "months") |>
    tar_target()

  variable_summaries = summary_table(year_summaries, "variables") |>
    tar_target(format = "rds")

  key_summaries = summary_table(year_summaries, "keys") |>
    tar_target()

  pair_summaries = summary_table(year_summaries, "pairs") |>
    tar_target()

  rule_summaries = summary_table(year_summaries, "rules") |>
    tar_target()

  # docs availability set by hand: blank (Basic earnings variables) or a
  # later start than the data suggest (constant fills before a question existed)
  docs_overrides_file = "docs_availability_overrides.csv" |>
    tar_file()

  docs_variables = build_docs_variables(registry, month_summaries, docs_overrides_file) |>
    tar_target()

  docs_metadata = write_docs_metadata(docs_variables, value_labels, variable_notes, docs_dir) |>
    tar_target(format = "file")

  # variables holding one value for everyone in a year (often a default fill
  # where a question wasn't asked), for review: reports/constant_values.csv
  docs_constant_values_csv = create_csv(constant_values_report(variable_summaries),
                                        file.path(basic_config$paths$reports, "constant_values.csv")) |>
    tar_target(format = "file")

  # the wage-limit table on the docs site (methodology/wagevariables.qmd)
  docs_wage_limits = write_wage_limits(cpi, wage_bounds, docs_dir) |>
    tar_target(format = "file")

  # figure data (R/figures.R): each year's summaries, then complete years
  # combined into one CSV per figure next to the metadata (website/data/figures/)
  docs_figures_basic = figure_summaries_year(basic_extract, "basic") |>
    tar_target(pattern = map(basic_extract), format = "rds", resources = docs_resources, garbage_collection = TRUE)

  docs_figures_org = figure_summaries_year(org_extract, "org") |>
    tar_target(pattern = map(org_extract), format = "rds", resources = docs_resources, garbage_collection = TRUE)

  docs_figures_may = figure_summaries_year(may_extract, "may") |>
    tar_target(pattern = map(may_extract), format = "rds", resources = docs_resources, garbage_collection = TRUE)

  docs_figure_end_year = figure_end_year(release_month) |>
    tar_target(format = "rds")

  docs_figure_data = write_figure_data(dplyr::bind_rows(docs_figures_basic, docs_figures_org, docs_figures_may),
                                       cpi, figure_states(state_geocodes, value_labels), docs_figure_end_year,
                                       file.path(dirname(docs_dir), "figures")) |>
    tar_target(format = "file")

  ##############
  # VALIDATION #
  ##############
  # gates on the per-year summaries (R/validate.R); each fails with what
  # broke it, and error = "continue" lets every gate report and the rest of
  # the build finish (tar_make() then lists the failed gates)
  # variables that must never be missing, per sample, from a given year
  required_variables_file = "checks/required_variables.csv" |>
    tar_file()

  validate_required = check_required_variables(month_summaries, required_variables_file) |>
    tar_target(error = "continue")

  # no two rows of a month share their identifiers
  validate_keys = check_unique_keys(key_summaries) |>
    tar_target(error = "continue")

  # every value of a labelled variable has a label, apart from the listed
  # exceptions and the variables that label just a top code
  unlabelled_values_allowed_file = "checks/unlabelled_values_allowed.csv" |>
    tar_file()

  validate_labelled = check_labelled_values(variable_summaries, value_labels, unlabelled_values_allowed_file) |>
    tar_target(error = "continue")

  # values without a value label, for review (reports/unlabelled_values.csv)
  unlabelled_values_csv = create_csv(unlabelled_values_report(variable_summaries, value_labels),
                                     file.path(basic_config$paths$reports, "unlabelled_values.csv")) |>
    tar_target(format = "file")

  # values within each variable's limits (age, hours, weights, wages, ...)
  value_ranges_file = "checks/value_ranges.csv" |>
    tar_file()

  validate_ranges = check_value_ranges(month_summaries, value_ranges_file, wage_bounds) |>
    tar_target(error = "continue")

  # metro area and state-county codes in Census's lists
  area_codes_file = "checks/area_codes.csv" |>
    tar_file()

  area_codes_extra_file = "checks/area_codes_extra.csv" |>
    tar_file()

  validate_area_codes = check_area_codes(variable_summaries, pair_summaries, area_codes_file, area_codes_extra_file) |>
    tar_target(error = "continue")

  # no row breaks a rule across variables, apart from the listed months
  value_rules_allowed_file = "checks/value_rules_allowed.csv" |>
    tar_file()

  validate_rules = check_value_rules(rule_summaries, value_rules_allowed_file) |>
    tar_target(error = "continue")

  # year-to-year shifts in each variable's values: a report, and a warning
  # (not a failure) for the large ones (reports/distribution_shifts.csv)
  distribution_shifts = distribution_shifts_report(variable_summaries, skip = registry$variable[registry$family == "ids"]) |>
    tar_target()

  distribution_shifts_csv = create_csv(distribution_shifts, file.path(basic_config$paths$reports, "distribution_shifts.csv")) |>
    tar_target(format = "file")

  warn_shifts = warn_distribution_shifts(distribution_shifts) |>
    tar_target()
})
