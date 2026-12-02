# Per-year summaries of every sample's extract (R/checks/summaries.R), read by the
# checks, the notes and the docs, so none of them loads the extracts again.
# A year's summary reruns only when its extract (or the rules) changes.
# Reads from other files: *_extract (basic.R, may.R, march.R).

summaries_targets <- tar_assign({
  # rules across variables (checks/value_rules.csv), counted row by row as
  # each year is summarised; editing the rules reruns every summary
  value_rules_file <- "checks/value_rules.csv" |>
    tar_file()

  value_rules <- readr::read_csv(value_rules_file, col_types = "cccc", na = "") |>
    tar_target()

  # per-year summaries of each extract (R/checks/summaries.R), which the docs and
  # the validation gates read: per variable and month (rows, missing, min,
  # max, mean, fractions), per variable and year (distinct values and their
  # counts), per month (duplicated identifiers, rule breaks, weighted labor
  # market statistics), state-county pairs
  year_summary_basic <- summarise_year(basic_extract, "basic", value_rules) |>
    tar_target(
      pattern = map(basic_extract),
      format = "rds",
      resources = docs_resources,
      garbage_collection = TRUE
    )

  year_summary_org <- summarise_year(org_extract, "org", value_rules) |>
    tar_target(
      pattern = map(org_extract),
      format = "rds",
      resources = docs_resources,
      garbage_collection = TRUE
    )

  year_summary_may <- summarise_year(may_extract, "may", value_rules) |>
    tar_target(
      pattern = map(may_extract),
      format = "rds",
      resources = docs_resources,
      garbage_collection = TRUE
    )

  year_summary_march <- summarise_year(march_extract, "march", value_rules) |>
    tar_target(
      pattern = map(march_extract),
      format = "rds",
      resources = docs_resources,
      garbage_collection = TRUE
    )

  # every sample-year's summaries, then one table of each kind
  year_summaries <- dplyr::bind_rows(
    year_summary_basic,
    year_summary_org,
    year_summary_may,
    year_summary_march
  ) |>
    tar_target(format = "rds")

  month_summaries <- summary_table(year_summaries, "months") |>
    tar_target()

  variable_summaries <- summary_table(year_summaries, "variables") |>
    tar_target(format = "rds")

  key_summaries <- summary_table(year_summaries, "keys") |>
    tar_target()

  pair_summaries <- summary_table(year_summaries, "pairs") |>
    tar_target()

  rule_summaries <- summary_table(year_summaries, "rules") |>
    tar_target()

  # weighted monthly labor market statistics (Basic, ORG), for the new-month check
  indicator_summaries <- summary_table(year_summaries, "indicators") |>
    tar_target()
})
