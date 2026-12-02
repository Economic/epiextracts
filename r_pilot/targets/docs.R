# Docs data for the Quarto site (website/): variable metadata, the
# wage-limit table and figure data; the site renders separately (make docs).
# Reads from other files: the summaries (summaries.R), variable_notes
# (release.R), *_extract, cpi and wage_bounds.

docs_targets <- tar_assign({
  # metadata for the Quarto site (website/, R/docs/docs.R), from the summaries;
  # the site renders separately (make docs)
  docs_variables <- build_docs_variables(registry, month_summaries, docs_overrides_file) |>
    tar_target()

  docs_metadata <- write_docs_metadata(docs_variables, value_labels, variable_notes, docs_dir) |>
    tar_target(format = "file")

  # variables holding one value for everyone in a year (often a default fill
  # where a question wasn't asked), for review: reports/constant_values.csv
  docs_constant_values_csv <- create_csv(
    constant_values_report(variable_summaries),
    file.path(basic_config$paths$reports, "constant_values.csv")
  ) |>
    tar_target(format = "file")

  # the wage-limit table on the docs site (methodology/wagevariables.qmd)
  docs_wage_limits <- write_wage_limits(cpi, wage_bounds, docs_dir) |>
    tar_target(format = "file")

  # figure data (R/docs/figures.R): each year's summaries, then complete years
  # combined into one CSV per figure next to the metadata (website/data/figures/)
  docs_figures_basic <- figure_summaries_year(basic_extract, "basic") |>
    tar_target(
      pattern = map(basic_extract),
      format = "rds",
      resources = docs_resources,
      garbage_collection = TRUE
    )

  docs_figures_org <- figure_summaries_year(org_extract, "org") |>
    tar_target(
      pattern = map(org_extract),
      format = "rds",
      resources = docs_resources,
      garbage_collection = TRUE
    )

  docs_figures_may <- figure_summaries_year(may_extract, "may") |>
    tar_target(
      pattern = map(may_extract),
      format = "rds",
      resources = docs_resources,
      garbage_collection = TRUE
    )

  docs_figure_end_year <- figure_end_year(release_month) |>
    tar_target(format = "rds")

  docs_figure_data <- write_figure_data(
    dplyr::bind_rows(docs_figures_basic, docs_figures_org, docs_figures_may),
    cpi,
    figure_states(state_geocodes, value_labels),
    docs_figure_end_year,
    file.path(dirname(docs_dir), "figures")
  ) |>
    tar_target(format = "file")
})
