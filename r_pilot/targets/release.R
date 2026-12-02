# The release files: the variables' notes (R/write/notes.R: sources from the
# recode functions and the raw files' columns, availability from the
# summaries, the hand-written caveats), then each sample's unstamped files
# copied to output_dir with the release version and the notes (R/write/stamp.R),
# and each stamped file read back and checked (R/checks/release_files.R).
# Reads from other files: the raw caches and *_feather/*_dta (basic.R,
# may.R, march.R), month_summaries (summaries.R), release_version and
# docs_overrides_file (inputs.R).

release_targets <- tar_assign({
  # hand-written caveats for the variable notes (R/write/notes.R)
  caveats_file <- "variable_caveats.csv" |>
    tar_file()

  # every raw column each source reads, by month (source notes)
  raw_columns_by_month <- raw_column_months(c(raw_parquet, may_raw, march_raw), telework_parquet) |>
    tar_target()

  availability_for_notes <- notes_availability(month_summaries, docs_overrides_file) |>
    tar_target()

  variable_notes <- build_variable_notes(
    recode_registry,
    list(
      basic = basic_recode_functions(),
      org = basic_recode_functions(),
      may = may_recode_functions(),
      march = march_recode_functions()
    ),
    raw_columns_by_month,
    month_summaries,
    availability_for_notes,
    caveats_file
  ) |>
    tar_target()

  # each sample's files copied to output_dir with the release version and
  # the notes (R/write/stamp.R), so a new release restamps every file in minutes
  basic_release <- stamp_release_files(
    c(basic_feather, basic_dta),
    output_dir,
    data_label("basic", release_version),
    notes_for(variable_notes, "basic")
  ) |>
    tar_target(format = "file")

  org_release <- stamp_release_files(
    c(org_feather, org_dta),
    output_dir,
    data_label("org", release_version),
    notes_for(variable_notes, "org")
  ) |>
    tar_target(format = "file")

  may_release <- stamp_release_files(
    c(may_feather, may_dta),
    output_dir,
    data_label("may", release_version),
    notes_for(variable_notes, "may")
  ) |>
    tar_target(format = "file")

  march_release <- stamp_release_files(
    c(march_feather, march_dta),
    output_dir,
    data_label("march", release_version),
    notes_for(variable_notes, "march")
  ) |>
    tar_target(format = "file")

  # each stamped file, read back (headers only), holds what the pipeline
  # meant to write: data label, columns, labels, value labels, notes, and its
  # content file's rows and storage types
  validate_basic_files <- check_release_files(
    basic_release,
    "basic",
    files_registry,
    value_labels,
    notes_for(variable_notes, "basic"),
    data_label("basic", release_version),
    content_dir
  ) |>
    tar_target(error = "continue")

  validate_org_files <- check_release_files(
    org_release,
    "org",
    files_registry,
    value_labels,
    notes_for(variable_notes, "org"),
    data_label("org", release_version),
    content_dir
  ) |>
    tar_target(error = "continue")

  validate_may_files <- check_release_files(
    may_release,
    "may",
    files_registry,
    value_labels,
    notes_for(variable_notes, "may"),
    data_label("may", release_version),
    content_dir
  ) |>
    tar_target(error = "continue")

  validate_march_files <- check_release_files(
    march_release,
    "march",
    files_registry,
    value_labels,
    notes_for(variable_notes, "march"),
    data_label("march", release_version),
    content_dir
  ) |>
    tar_target(error = "continue")
})
