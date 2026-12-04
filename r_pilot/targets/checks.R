# Validation gates on the summaries (R/checks/validate.R). Each fails with the
# sample, variable and years that broke it; error = "continue" lets every
# gate report and the rest of the build finish (tar_make() then lists the
# failed gates). Lists in checks/. Reads from other files: the summaries
# (summaries.R), wage_bounds and release_version (inputs.R); release_month
# and latest_march come from config/release.yml (_targets.R).

checks_targets <- tar_assign({
  # variables that must never be missing, per sample, from a given year
  required_variables_file <- "checks/required_variables.csv" |>
    tar_file()

  validate_required <- check_required_variables(month_summaries, required_variables_file) |>
    tar_target(error = "continue")

  # no two rows of a month share their identifiers
  validate_keys <- check_unique_keys(key_summaries) |>
    tar_target(error = "continue")

  # every value of a labelled variable has a label, apart from the listed
  # exceptions and the variables that label just a top code
  unlabelled_values_allowed_file <- "checks/unlabelled_values_allowed.csv" |>
    tar_file()

  validate_labelled <- check_labelled_values(
    variable_summaries,
    value_labels,
    unlabelled_values_allowed_file
  ) |>
    tar_target(error = "continue")

  # values without a value label, for review (reports/unlabelled_values.csv)
  unlabelled_values_csv <- create_csv(
    unlabelled_values_report(variable_summaries, value_labels),
    file.path(basic_config$paths$reports, "unlabelled_values.csv")
  ) |>
    tar_target(format = "file")

  # values within each variable's limits (age, hours, weights, wages, ...)
  value_ranges_file <- "checks/value_ranges.csv" |>
    tar_file()

  validate_ranges <- check_value_ranges(month_summaries, value_ranges_file, wage_bounds) |>
    tar_target(error = "continue")

  # metro area and state-county codes in Census's lists
  area_codes_file <- "checks/area_codes.csv" |>
    tar_file()

  area_codes_extra_file <- "checks/area_codes_extra.csv" |>
    tar_file()

  validate_area_codes <- check_area_codes(
    variable_summaries,
    pair_summaries,
    area_codes_file,
    area_codes_extra_file
  ) |>
    tar_target(error = "continue")

  # no row breaks a rule across variables, apart from the listed months
  value_rules_allowed_file <- "checks/value_rules_allowed.csv" |>
    tar_file()

  validate_rules <- check_value_rules(rule_summaries, value_rules_allowed_file) |>
    tar_target(error = "continue")

  # year-to-year shifts in each variable's values: a report, and a warning
  # (not a failure) for the large ones checks/expected_shifts.csv doesn't
  # list (reports/distribution_shifts.csv)
  expected_shifts_file <- "checks/expected_shifts.csv" |>
    tar_file()

  distribution_shifts <- distribution_shifts_report(
    variable_summaries,
    skip = registry$variable[registry$family == "ids"]
  ) |>
    mark_expected_shifts(expected_shifts_file) |>
    tar_target()

  distribution_shifts_csv <- create_csv(
    distribution_shifts,
    file.path(basic_config$paths$reports, "distribution_shifts.csv")
  ) |>
    tar_target(format = "file")

  warn_shifts <- warn_distribution_shifts(distribution_shifts) |>
    tar_target()

  # every year but the current one summarises as in the previous release
  # (checks/summary_baseline.csv), apart from checks/expected_changes.csv.
  # This run's fingerprints go to reports/summary_fingerprints.csv: after a
  # release, copy them to checks/summary_baseline.csv and commit
  summary_baseline_file <- "checks/summary_baseline.csv" |>
    tar_file()

  expected_changes_file <- "checks/expected_changes.csv" |>
    tar_file()

  release_fingerprints <- summary_fingerprints(
    month_summaries,
    variable_summaries,
    release_version
  ) |>
    tar_target()

  release_fingerprints_csv <- create_csv(
    release_fingerprints,
    file.path(basic_config$paths$reports, "summary_fingerprints.csv")
  ) |>
    tar_target(format = "file")

  validate_regression <- check_regression(
    release_fingerprints,
    summary_baseline_file,
    expected_changes_file,
    c(basic = release_month$latest_year, org = release_month$latest_year, march = latest_march)
  ) |>
    tar_target(error = "continue")

  # the latest month's labor market statistics and missing shares against
  # the previous 12 months: a report, and a warning (not a failure) for
  # those outside their band (checks/new_month_bands.csv)
  new_month_bands_file <- "checks/new_month_bands.csv" |>
    tar_file()

  new_month <- new_month_report(
    indicator_summaries,
    month_summaries,
    new_month_bands_file,
    release_month
  ) |>
    tar_target()

  new_month_csv <- create_csv(new_month, file.path(basic_config$paths$reports, "new_month.csv")) |>
    tar_target(format = "file")

  new_month_warning <- warn_new_month(new_month) |>
    tar_target()
})
