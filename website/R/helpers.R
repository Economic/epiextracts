# Shared helpers for the Quarto site. Paths are relative to website/ (execute-dir: project).

repo_root <- ".."

# Print a source file as a fenced code block (replaces mkdocs --8<-- snippets).
# Four backticks so files that contain ``` don't close the fence early.
code_block_fun <- function(path, lang) {
  code <- readLines(file.path(repo_root, path), warn = FALSE)
  cat("````", lang, "\n", paste(code, collapse = "\n"), "\n````\n", sep = "")
}

# Hourly wage trimming limits by year (replaces the extremewages.csv that
# create_extracts.ado writes), from the same CPI function the pipeline uses:
# actual CPI-U-RS plus the CBO projection in config/cpi_projection.yml.
wage_limits_fun <- function() {
  source(file.path(repo_root, "r_pilot/R/helpers.R"))
  source(file.path(repo_root, "r_pilot/R/cpi.R"))
  cpi <- cpi_annual_fun(file.path(repo_root, "suppdata/cpiurs_extended.csv"),
                        file.path(repo_root, "config/cpi_projection.yml"))

  # limits are $0.50 and $100 in 1989 dollars
  dplyr::inner_join(cpi, build_wage_bounds(cpi), by = "year") |>
    dplyr::filter(year >= 1962) |>
    dplyr::rename(cpiurs_extended = cpi_u_rs)
}

# MkDocs admonitions -> Quarto callouts:
#   !!! warning "Title"        ::: {.callout-warning title="Title"}
#       indented body     ->   body
#                              :::
admonitions_to_callouts_fun <- function(lines) {
  out <- character(0)
  in_box <- FALSE
  for (line in lines) {
    # an indented (or blank) line continues the open box
    if (in_box && (grepl("^(    |\t)", line) || line == "")) {
      out <- c(out, sub("^(    |\t)", "", line))
      next
    }
    if (in_box) {
      out <- c(out, ":::", "")
      in_box <- FALSE
    }
    # an admonition header opens a new box
    header <- regmatches(line, regexec('^!!!\\s+(\\w+)\\s*(?:"([^"]*)")?\\s*$', line, perl = TRUE))[[1]]
    if (length(header) > 0) {
      title <- if (header[3] != "") paste0(' title="', header[3], '"') else ""
      out <- c(out, paste0("::: {.callout-", header[2], title, "}"))
      in_box <- TRUE
    } else {
      out <- c(out, line)
    }
  }
  if (in_box) out <- c(out, ":::")
  out
}

# A MkDocs page as Quarto markdown: callouts for admonitions, .qmd links,
# the release values for {{ release.* }}, and without its "# Title" line
# (the .qmd's YAML carries the title). Used for pages MkDocs still
# publishes until the switch (the changelogs), so there is one file to edit.
mkdocs_page_fun <- function(path) {
  release <- yaml::read_yaml(file.path(repo_root, "config/release.yml"))
  lines <- readLines(file.path(repo_root, path), warn = FALSE)
  # drop the page's top-level title
  lines <- lines[-which(grepl("^# ", lines))[1]]
  admonitions_to_callouts_fun(lines) |>
    paste(collapse = "\n") |>
    gsub(pattern = "{{ release.version[:4] }}", replacement = substr(release$version, 1, 4), fixed = TRUE) |>
    gsub(pattern = "{{ release.version }}", replacement = release$version, fixed = TRUE) |>
    gsub(pattern = "{{ release.latestmarch }}", replacement = release$latestmarch, fixed = TRUE) |>
    # MkDocs links point at .md pages; Quarto pages are .qmd
    gsub(pattern = "(\\]\\([^)#]*?)\\.md(#[^)]*)?\\)", replacement = "\\1.qmd\\2)", perl = TRUE) |>
    cat()
}

# ---- availability from the pipeline's docs metadata (data/metadata/) ----------
docs_variables <- read.csv("data/metadata/variables.csv", colClasses = "character", na.strings = character())

# a variable's availability text in one sample (basic, org, may, march)
availability_fun <- function(var, sample) {
  text <- docs_variables[[sample]][docs_variables$variable == var]
  if (length(text) == 0 || text == "") "Not available" else text
}

# the first year a variable has data in one sample ("All years" = the
# sample's first year)
start_year_fun <- function(var, sample) {
  text <- availability_fun(var, sample)
  if (text == "All years") return(c(basic = 1976, org = 1979, may = 1973, march = 1962)[[sample]])
  as.integer(substr(text, 1, 4))
}

# ---- R code from the pipeline (r_pilot/R/) -------------------------------------
# a fenced block with the named pipeline functions and the pipeline helpers
# they call, as on the variable pages
r_functions_block_fun <- function(functions) {
  source("R/code_snippets.R", local = TRUE)
  pipeline_functions <- read_pipeline_functions_fun()
  shown <- unique(unlist(lapply(functions, function_with_helpers_fun, pipeline_functions = pipeline_functions)))
  code <- vapply(shown, function(f) pipeline_functions[[f]]$text, character(1))
  cat("````r\n", paste(code, collapse = "\n\n"), "\n````\n", sep = "")
}
