# Generate the variable pages and variable index as .qmd files
# (replaces code/docs/docwrite.do and code/docs/variableindex.do).
# Run from website/: Rscript R/build_variable_pages.R
#
# Inputs: the docs metadata the R pipeline writes (data/metadata/: label,
# group and availability per sample for every exported variable, plus value
# labels), the description files in code/docs/descriptions/, and the R code
# in r_pilot/R/ (see R/code_snippets.R).
library(dplyr)
library(purrr)

repo_root    <- ".."
codedocs     <- file.path(repo_root, "code/docs")
metadata_dir <- "data/metadata"
pages_dir    <- "variables"
source("R/helpers.R")
source("R/code_snippets.R")

# every exported variable: label, group, availability text per sample
variables <- readr::read_csv(file.path(metadata_dir, "variables.csv"),
                             col_types = readr::cols(.default = "c"), na = character())
value_labels <- readr::read_csv(file.path(metadata_dir, "value_labels.csv"), show_col_types = FALSE)

# which samples each variable belongs to, and each source's recode function
registry <- readr::read_csv(file.path(r_pilot_dir, "variables.csv"), show_col_types = FALSE)
var_functions <- readr::read_csv(file.path(r_pilot_dir, "variable_functions.csv"), show_col_types = FALSE)
# unpublished intermediate variables (e.g. raw_age): their functions are shown
# on the pages of the variables computed from them
intermediates <- registry$variable[!registry$export]
pipeline_functions <- read_pipeline_functions_fun()
check_functions_fun(var_functions, pipeline_functions)

# earnings variables: documented for May and ORG only, though Basic carries them
earnings_variables <- readr::read_csv(file.path(r_pilot_dir, "docs_availability_overrides.csv"),
                                      col_types = readr::cols(.default = "c"), na = character()) |>
  filter(sample == "basic", text == "") |>
  pull(variable)
# union variables: like earnings, asked in May before ORG existed
union_variables <- c("union", "unmem", "uncov")

# variables the wage methodology page explains (top-codes, Pareto
# imputation, hours imputation, trimming): their pages link to it
wage_method_variables <- c(
  "wage", "wageotc", "wage_noadj", "wageotc_noadj", "weekpay", "weekpay_noadj",
  "tc_weekpay", "earnhour", "hoursu1i"
)

# every variable needs a short description: stop rather than publish an empty section
desc_path_fun <- function(var, type) file.path(codedocs, "descriptions", type, paste0(var, "_", type, ".md"))
no_description <- variables$variable[!file.exists(desc_path_fun(variables$variable, "shortdesc"))]
if (length(no_description) > 0) stop("no short description in code/docs/descriptions/shortdesc/: ", paste(no_description, collapse = ", "))

# MkDocs admonitions -> Quarto callouts: admonitions_to_callouts_fun() in R/helpers.R

# read a markdown description file if it exists, else NULL
read_desc_fun <- function(var, type) {
  path <- desc_path_fun(var, type)
  if (!file.exists(path)) return(NULL)
  text <- readLines(path, warn = FALSE) |>
    admonitions_to_callouts_fun() |>
    paste(collapse = "\n")

  # links to a variable's page (`[x](x.md)`, `[x](../income/x.md)`) go to its
  # current category, which can differ from the MkDocs site's: the description
  # files stay MkDocs-compatible until the cutover
  links <- gregexpr("\\]\\(([^)#]*/)?[a-z0-9_]+\\.md(#[^)]*)?\\)", text, perl = TRUE)
  regmatches(text, links) <- list(vapply(regmatches(text, links)[[1]], function(link) {
    target <- sub("^\\]\\(([^)#]*/)?([a-z0-9_]+)\\.md(#[^)]*)?\\)$", "\\2", link, perl = TRUE)
    anchor <- sub("^[^#]*(#[^)]*)?\\)$", "\\1", link, perl = TRUE)
    group <- variables$group[variables$variable == target]
    if (length(group) == 1) paste0("](../", group, "/", target, ".qmd", anchor, ")") else link
  }, character(1)))

  # other MkDocs links point at .md pages; Quarto pages are .qmd
  gsub(pattern = "(\\]\\([^)#]*?)\\.md(#[^)]*)?\\)", replacement = "\\1.qmd\\2)", text, perl = TRUE)
}

# write a generated file only when its content changed, so quarto preview's
# file watcher re-renders just the pages that actually differ
write_if_changed_fun <- function(text, path) {
  if (file.exists(path) && identical(readLines(path, warn = FALSE), strsplit(text, "\n")[[1]])) return(invisible(path))
  writeLines(text, path)
  invisible(path)
}

# wrap HTML so pandoc passes it through untouched
raw_html_fun <- function(html) paste0("```{=html}\n", paste(html, collapse = "\n"), "\n```")

# value labels (replaces valuelabel2md.ado): a compact list when short,
# a searchable table (filtered by search.js) when long
value_list_max <- 12
value_labels_html_fun <- function(var) {
  labels <- value_labels |>
    filter(variable == var) |>
    arrange(value)
  if (nrow(labels) == 0) return(NULL)
  values <- htmltools::htmlEscape(format(labels$value, scientific = FALSE, trim = TRUE, drop0trailing = TRUE))
  text <- htmltools::htmlEscape(labels$label)

  if (nrow(labels) <= value_list_max) {
    html <- c('<dl class="value-list">', paste0("<dt>", values, "</dt><dd>", text, "</dd>"), "</dl>")
  } else {
    html <- c(
      '<div class="value-search">',
      paste0('<input type="search" class="form-control form-control-sm" placeholder="Search ', nrow(labels),
             ' values" aria-label="Search values">'),
      paste0('<p class="value-count">Showing ', nrow(labels), " of ", nrow(labels), "</p>"),
      '<div class="value-scroll"><table class="table table-sm value-table">',
      "<thead><tr><th>Value</th><th>Label</th></tr></thead><tbody>",
      paste0("<tr><td>", values, "</td><td>", text, "</td></tr>"),
      "</tbody></table></div></div>"
    )
  }
  raw_html_fun(html)
}

# timeline scale shared by every page: first March year to the latest data month
release <- yaml::read_yaml(file.path(repo_root, "config/release.yml"))
latest_data <- release$latestdata
timeline_start <- 1962
# the figures stop at the last complete year of monthly data (as the pipeline's figure_end_year())
latest_parts <- as.integer(strsplit(latest_data, "m")[[1]])
figure_end_year <- if (latest_parts[2] == 12) latest_parts[1] else latest_parts[1] - 1L
# each sample's full range, shown when a variable is available in "All years"
sample_full_range <- c(Basic = "1976 - present", ORG = "1979 - present", May = "1973 - 1981",
                       March = paste0("1962 - ", if (as.integer(release$latestmarch) == as.integer(substr(latest_data, 1, 4))) "present" else release$latestmarch))

# "1995m9" / "1994" / "present" -> decimal year; an end date covers its whole month or year
date_to_decimal_fun <- function(x, side) {
  if (x == "present") x <- latest_data
  parts <- as.numeric(strsplit(x, "m")[[1]])
  year <- parts[1]
  month <- if (length(parts) == 2) parts[2] else if (side == "start") 1 else 12
  if (is.na(year) || year < timeline_start || year > 2100) {
    warning("unparseable availability date: ", x)
    return(NA_real_)
  }
  year + (month - if (side == "start") 1 else 0) / 12
}

# "1979 - 1993, 1995m9 - present" -> one row per contiguous period
availability_periods_fun <- function(text, sample) {
  if (text == "All years") text <- sample_full_range[[sample]]
  strsplit(text, ",")[[1]] |>
    trimws() |>
    map(~ {
      ends <- trimws(strsplit(.x, " - ")[[1]])
      # a single year or month ("1981") is both start and end
      if (length(ends) == 1) ends <- c(ends, ends)
      tibble(
        label = .x,
        start = date_to_decimal_fun(ends[1], "start"),
        end = date_to_decimal_fun(ends[2], "end")
      )
    }) |>
    list_rbind()
}

# availability as timeline bars, one row per sample
availability_html_fun <- function(row) {
  samples <- c(Basic = row$basic, ORG = row$org, May = row$may, March = row$march)
  timeline_end <- date_to_decimal_fun("present", "end")
  pct_fun <- function(x) sprintf("%.2f%%", 100 * (x - timeline_start) / (timeline_end - timeline_start))

  # decade tick labels along the top
  ticks <- seq(1970, floor(timeline_end), by = 10)
  axis <- c(
    '<div class="timeline-row timeline-axis"><div></div><div class="timeline-track">',
    paste0('<span style="left:', pct_fun(ticks), '">', ticks, "</span>"),
    "</div><div></div></div>"
  )

  # one bar per period; samples without the variable get an empty track
  rows <- imap(samples, ~ {
    if (.x == "") {
      bars <- character(0)
      text <- '<span class="text-muted">Not available</span>'
    } else {
      periods <- availability_periods_fun(.x, .y) |> filter(!is.na(start), !is.na(end))
      bars <- paste0('<span class="timeline-bar" style="left:', pct_fun(periods$start),
                     ";width:", pct_fun(periods$end - periods$start + timeline_start),
                     '" title="', .y, ": ", periods$label, '"></span>')
      # spell out "All years" as the sample's actual range
      text <- htmltools::htmlEscape(if (.x == "All years") sample_full_range[[.y]] else .x)
    }
    c('<div class="timeline-row">',
      paste0('<div class="timeline-sample">', .y, "</div>"),
      '<div class="timeline-track">', bars, "</div>",
      paste0('<div class="timeline-text">', text, "</div>"),
      "</div>")
  }) |>
    unlist()

  raw_html_fun(c('<div class="timeline">', axis, rows, "</div>"))
}

# a pointer to the wage methodology page, for the variables it covers
wage_method_note_fun <- function(var) {
  if (!var %in% wage_method_variables) return(NULL)
  paste0(
    '::: {.callout-note title="How EPI adjusts wages"}\n',
    "Top-coded earnings, imputed hours and outlier trimming for this variable are explained in the ",
    "[wage methodology](../../methodology/wagevariables.qmd).\n:::"
  )
}

# which sample to use for earnings and union variables over time
sample_note_fun <- function(var) {
  topic <- if (var %in% earnings_variables) "earnings" else if (var %in% union_variables) "union" else return(NULL)
  basic_line <- if (topic == "earnings") {
    paste0(" The Basic monthly files also carry this variable for respondents in their outgoing rotation months,",
           " but the ORG extracts are the sample to use for it.")
  } else ""
  paste0(
    '::: {.callout-tip title="Which sample to use"}\n',
    "The CPS asked ", topic, " questions in the May supplement (1973-1981) before the Outgoing Rotation Group ",
    "(ORG) files began in 1979, so ", topic, " analysis back in time uses the May extracts for the earlier years ",
    "and the ORG extracts after.", basic_line, "\n:::"
  )
}

# collapsed callout holding a code block
code_callout_fun <- function(title, lang, code) {
  c(
    paste0('::: {.callout-note collapse="true" title="', title, '"}'),
    paste0("````", lang), code, "````",
    ":::"
  ) |>
    paste(collapse = "\n")
}

# the variable's R code, one block per data source (sources sharing code share a block)
code_section_fun <- function(var) {
  var_samples <- strsplit(registry$samples[registry$variable == var], ";")[[1]]
  snippets <- variable_snippets_fun(var, var_samples, var_functions, pipeline_functions, intermediates)
  if (nrow(snippets) == 0) return(NULL)
  blocks <- map2_chr(snippets$title, snippets$code, ~ code_callout_fun(.x, "r", .y))
  paste0("## Code\n\n", paste(blocks, collapse = "\n\n"))
}

# A fingerprint of everything a figure draws on: its script, the shared
# helpers, and the data and shape files the script names. It goes in the
# page's YAML, so a change to any of them changes the page and Quarto's
# freeze re-runs the figure (freeze only watches the page's own text).
figure_fingerprint_fun <- function(script) {
  code <- readLines(script, warn = FALSE)
  named <- function(fun, dir, ext) {
    names <- regmatches(code, regexpr(paste0(fun, '\\("[^"]+"\\)'), code))
    file.path(dir, paste0(gsub(paste0(fun, '\\("|"\\)'), "", names), ext))
  }
  inputs <- c(script, "R/figure_helpers.R",
              named("figure_data_fun", "data/figures", ".csv"),
              named("map_shapes_fun", "data/shapes", ".rds"))
  unname(tools::md5sum(inputs[file.exists(inputs)])) |>
    paste(collapse = "") |>
    (\(x) substr(digest_fun(x), 1, 12))()
}
digest_fun <- function(x) {
  f <- tempfile()
  writeLines(x, f)
  unname(tools::md5sum(f))
}

# assemble one variable page; sections without content are dropped
variable_page_fun <- function(var) {
  row <- filter(variables, variable == var)
  figure_script <- file.path("R/figures", paste0(var, "_figure.R"))
  figure_note <- file.path("R/figures", paste0(var, "_figure.md"))

  # detailed comments: notes about the figure (the Stata analysis scripts
  # wrote these into the longdesc files)
  comments <- c(
    read_desc_fun(var, "longdesc"),
    # {end_year} in a note is the figures' last year
    if (file.exists(figure_note)) gsub("{end_year}", figure_end_year, paste(readLines(figure_note, warn = FALSE), collapse = "\n"), fixed = TRUE)
  )

  # figure chunk runs the plotting script; its code isn't shown (showing it
  # as a runnable example is tabled until after the cutover)
  figure <- if (file.exists(figure_script)) {
    paste0("```{r}\n#| echo: false\n#| file: ", figure_script, "\n```")
  }

  # titles are YAML strings: escape the label's quotes and backslashes
  title <- gsub('(["\\\\])', "\\\\\\1", paste0("`", var, "`: ", row$label))
  sections <- list(
    paste0("---\ntitle: \"", title, "\"\n",
           if (!is.null(figure)) paste0("figure-inputs: ", figure_fingerprint_fun(figure_script), "\n"),
           "# generated by R/build_variable_pages.R -- do not edit by hand\n---"),
    figure,
    paste0("## Description\n\n", paste(compact(list(read_desc_fun(var, "shortdesc"), wage_method_note_fun(var))), collapse = "\n\n")),
    paste0("## Availability\n\n", availability_html_fun(row), "\n\n",
           paste(compact(list(sample_note_fun(var), read_desc_fun(var, "availability"))), collapse = "\n\n")),
    if (!is.null(value_labels_html_fun(var))) paste0("## Values\n\n", value_labels_html_fun(var)),
    if (length(comments) > 0) paste0("## Detailed comments\n\n", paste(comments, collapse = "\n\n")),
    code_section_fun(var)
  )

  # write to variables/<group>/<var>.qmd
  dir.create(file.path(pages_dir, row$group), recursive = TRUE, showWarnings = FALSE)
  path <- file.path(pages_dir, row$group, paste0(var, ".qmd"))
  sections |>
    compact() |>
    paste(collapse = "\n\n") |>
    write_if_changed_fun(path)
}

# index of every variable, linked to its page, with its label and samples
index_page_fun <- function() {
  rows <- variables |>
    arrange(variable) |>
    mutate(
      link = paste0("[`", variable, "`](", group, "/", variable, ".qmd)"),
      # samples with any availability, in timeline order
      samples = pmap_chr(list(basic, org, may, march), ~ paste(c("Basic", "ORG", "May", "March")[c(...) != ""], collapse = ", "))
    )

  c(
    "---\ntitle: Available variables\n# generated by R/build_variable_pages.R -- do not edit by hand\n---\n",
    "Variable | Description | Samples",
    "---------|-------------|--------",
    paste(rows$link, "|", gsub("|", "\\|", rows$label, fixed = TRUE), "|", rows$samples)
  ) |>
    paste(collapse = "\n") |>
    write_if_changed_fun(file.path(pages_dir, "index.qmd"))
}

pages <- map_chr(variables$variable, variable_page_fun)
index_page_fun()

# remove pages of variables no longer exported (or moved to another group)
stale <- setdiff(list.files(pages_dir, pattern = "\\.qmd$", recursive = TRUE, full.names = TRUE),
                 c(pages, file.path(pages_dir, "index.qmd")))
invisible(file.remove(stale))
