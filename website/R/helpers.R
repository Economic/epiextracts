# Shared helpers for the Quarto site. Paths are relative to website/ (execute-dir: project).

repo_root <- ".."

# Print a source file as a fenced code block (replaces mkdocs --8<-- snippets).
# Four backticks so files that contain ``` don't close the fence early.
code_block_fun <- function(path, lang) {
  code <- readLines(file.path(repo_root, path), warn = FALSE)
  cat("````", lang, "\n", paste(code, collapse = "\n"), "\n````\n", sep = "")
}

# Hourly wage trimming limits by year, as the pipeline applied them
# (written by tar_make to data/metadata/wage_limits.csv, R/wages/cpi.R in r_pilot):
# year, price index (chained CPI-U, extended), lower and upper limit.
wage_limits_fun <- function() read.csv("data/metadata/wage_limits.csv")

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

# Blank lines where Pandoc needs them and MkDocs doesn't: around headings and
# before the first item of a list. Without them Pandoc reads "### Version ..."
# or "* item" right after a text line as part of that paragraph (the
# changelog rendered as one run-on paragraph). Code fences are left as is.
blank_lines_fun <- function(lines) {
  out <- character(0)
  in_fence <- FALSE
  is_item <- function(x) grepl("^\\s*([*+-]|[0-9]+\\.)\\s", x)
  for (line in lines) {
    # inside a code fence, copy lines unchanged
    if (grepl("^\\s*(```|~~~)", line)) in_fence <- !in_fence
    prev <- if (length(out) > 0) out[length(out)] else ""
    if (!in_fence && prev != "") {
      heading <- grepl("^#{1,6}\\s", line)
      after_heading <- grepl("^#{1,6}\\s", prev)
      # a list starts after a line that is neither an item nor indented under one
      list_start <- is_item(line) && !is_item(prev) && !grepl("^\\s", prev)
      if (heading || after_heading || list_start) out <- c(out, "")
    }
    out <- c(out, line)
  }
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
    blank_lines_fun() |>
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
