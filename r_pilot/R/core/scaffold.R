# Scaffold for a new variable (stage 6 item 1): writes every file entry a
# new variable needs, so adding one is "scaffold, write the function,
# preview, tar_make()". Run with scripts/new_variable.R; see the README's
# "Adding a variable". Rows go in by line, so the files' existing formatting
# (quoting, order) is untouched.

# the recode file each source's new functions go in; Census Basic is split by
# docs group
scaffold_census_basic_files <- c(
  demographics = "demographics.R",
  education = "demographics.R",
  employment = "labor.R",
  hours = "labor.R",
  income = "earnings.R",
  indocc = "industry.R",
  geography = "geography.R",
  health = "earnings.R",
  household = "demographics.R",
  poverty = "earnings.R",
  benefits = "earnings.R",
  id = "ids_weights.R",
  weights = "ids_weights.R"
)

# each website group's usual registry family (variables.csv `family`)
scaffold_default_family <- c(
  demographics = "demographics",
  education = "education",
  employment = "labor force",
  hours = "hours",
  income = "income",
  indocc = "industry",
  geography = "geography",
  health = "health insurance",
  household = "household",
  poverty = "poverty",
  benefits = "programs and housing",
  id = "ids",
  weights = "weights"
)

#' The recode file and function name for a new variable in one source.
scaffold_function_for <- function(variable, source, group) {
  switch(
    source,
    census_basic = list(
      file = file.path("R/recode/census_basic", scaffold_census_basic_files[[group]]),
      fn = paste0("recode_", variable)
    ),
    unicon_basic = list(file = "R/recode/unicon_basic.R", fn = paste0("recode_", variable, "_unicon")),
    unicon_may = list(file = "R/recode/unicon_may.R", fn = paste0("recode_", variable, "_unicon_may")),
    census_march = list(
      file = "R/recode/census_march.R",
      fn = paste0("recode_", variable, "_census_march")
    ),
    unicon_march = list(
      file = "R/recode/unicon_march.R",
      fn = paste0("recode_", variable, "_unicon_march")
    )
  )
}

#' Insert `new_lines` after the last line starting with `after_prefix`
#' (appended when none does).
insert_after_lines <- function(lines, after_prefix, new_lines) {
  at <- utils::tail(which(startsWith(lines, after_prefix)), 1)
  if (length(at) == 0) {
    return(c(lines, new_lines))
  }
  append(lines, new_lines, after = at)
}

#' One CSV line (no header) for a one-row table, quoted as readr quotes.
csv_line <- function(...) {
  sub("\n$", "", readr::format_csv(tibble::tibble(...), col_names = FALSE, na = ""))
}

#' Add a new variable's entries to the registry files under `pilot_dir`
#' (r_pilot/) and its short description under `docs_dir`
#' (code/docs/descriptions/). `spec` is a list: variable, label, group,
#' family, samples ("basic;org;may", "basic;org;may;march" or "march"),
#' after (the variable it follows in the column order), sources, raw (the
#' raw column the stubs read, if known), stata_type, tolerance, stage,
#' labels (named: value = label) and parity (add "new column" parity
#' exceptions, until the cutover). Returns the files changed; with
#' `dry_run` changes nothing and just returns them.
scaffold_variable <- function(spec, pilot_dir, docs_dir, dry_run = FALSE) {
  registry_lines <- readLines(file.path(pilot_dir, "variables.csv"))
  registry <- readr::read_csv(I(paste(registry_lines, collapse = "\n")), col_types = readr::cols(.default = "c"))

  # refuse what would make a broken registry
  if (spec$variable %in% registry$variable) {
    stop(spec$variable, " is already in variables.csv")
  }
  if (!spec$after %in% registry$variable) {
    stop("--after ", spec$after, " is not in variables.csv")
  }
  if (!spec$samples %in% c("basic;org;may", "basic;org;may;march", "march")) {
    stop("--samples must be basic;org;may, basic;org;may;march or march")
  }
  if (!spec$group %in% names(scaffold_census_basic_files)) {
    stop("--group must be one of: ", paste(names(scaffold_census_basic_files), collapse = ", "))
  }
  if (!spec$family %in% registry$family) {
    stop("--family must be one of: ", paste(sort(unique(registry$family)), collapse = ", "))
  }
  if (!all(spec$sources %in% data_sources)) {
    stop("--sources must be among: ", paste(data_sources, collapse = ", "))
  }
  changes <- list()

  # variables.csv: the row after --after, which sets its column order
  row <- csv_line(
    variable = spec$variable,
    family = spec$family,
    group = spec$group,
    stage = spec$stage,
    kind = "column",
    depends = NA,
    export = "TRUE",
    samples = spec$samples,
    tolerance = spec$tolerance,
    stata_type = spec$stata_type,
    label = spec$label
  )
  changes[["variables.csv"]] <- insert_after_lines(registry_lines, paste0(spec$after, ","), row)

  # variable_functions.csv: a row per source that has data, after --after's rows
  fns <- purrr::map(spec$sources, ~ scaffold_function_for(spec$variable, .x, spec$group))
  fn_rows <- purrr::map2_chr(spec$sources, fns, ~ csv_line(variable = spec$variable, source = .x, fn = .y$fn))
  changes[["variable_functions.csv"]] <- insert_after_lines(
    readLines(file.path(pilot_dir, "variable_functions.csv")),
    paste0(spec$after, ","),
    fn_rows
  )

  # sample_columns.csv: March's column order, after --after when March has it
  if (grepl("march", spec$samples)) {
    changes[["sample_columns.csv"]] <- insert_after_lines(
      readLines(file.path(pilot_dir, "sample_columns.csv")),
      paste0("march,", spec$after),
      paste0("march,", spec$variable)
    )
  }

  # value_labels.csv: the labels given, at the end
  if (length(spec$labels) > 0) {
    label_rows <- purrr::map2_chr(
      names(spec$labels),
      spec$labels,
      ~ csv_line(variable = spec$variable, value = .x, label = .y)
    )
    changes[["value_labels.csv"]] <- c(readLines(file.path(pilot_dir, "value_labels.csv")), label_rows)
  }

  # parity_metadata_exceptions.csv: Stata's files don't have the column yet
  if (isTRUE(spec$parity)) {
    samples <- strsplit(spec$samples, ";")[[1]]
    reason <- paste0("New variable, added ", format(Sys.Date()), " (not in Stata's published files)")
    changes[["parity_metadata_exceptions.csv"]] <- c(
      readLines(file.path(pilot_dir, "parity_metadata_exceptions.csv")),
      purrr::map_chr(samples, ~ csv_line(sample = .x, variable = spec$variable, check = "new column", reason = reason))
    )
  }

  # a function stub per source, appended to its recode file; it stops until
  # written, so a forgotten stub fails loudly
  raw <- spec$raw %||% "raw_column"
  for (i in seq_along(fns)) {
    f <- fns[[i]]
    arg <- if (startsWith(spec$sources[i], "unicon")) paste0("u_", raw) else raw
    if (spec$sources[i] == "census_march") arg <- paste0("m_", raw)
    stub <- c(
      "",
      paste0("# --- ", spec$variable, " ", strrep("-", max(3, 74 - nchar(spec$variable)))),
      "# Notes:",
      "# - (what a user needs to know about this source's version, or remove)",
      paste0(f$fn, " <- function(", arg, ") {"),
      paste0("  # TODO: recode ", arg, " to ", spec$variable, ", then remove this stop()"),
      paste0("  stop(\"", f$fn, "() is not written yet\")"),
      "}"
    )
    changes[[f$file]] <- c(changes[[f$file]] %||% readLines(file.path(pilot_dir, f$file)), stub)
  }

  # a test stub, skipped until written
  changes[["tests/testthat/test-recodes.R"]] <- c(
    readLines(file.path(pilot_dir, "tests/testthat/test-recodes.R")),
    "",
    paste0("test_that(\"", spec$variable, " is recoded as documented\", {"),
    paste0("  skip(\"TODO: test ", fns[[1]]$fn, "() on a few values\")"),
    "})"
  )

  # the website's short description (the pre-check flags the TODO)
  desc_file <- file.path(docs_dir, "shortdesc", paste0(spec$variable, "_shortdesc.md"))
  desc <- paste0("`", spec$variable, "` TODO: one sentence on what it measures.")

  if (!dry_run) {
    purrr::iwalk(changes, ~ writeLines(.x, file.path(pilot_dir, .y)))
    writeLines(desc, desc_file)
  }
  c(names(changes), desc_file)
}

#' Scaffold a new variable from the console or scripts/new_variable.R, with
#' the defaults filled in, then print the files changed and what's left to
#' do. Run from r_pilot/ after targets::tar_load_globals(), e.g.
#'   new_variable("newvar", label = "A new variable", group = "education",
#'     samples = "basic;org;may;march", after = "schenrl", raw = "peschenr",
#'     labels = c("0" = "No", "1" = "Yes"), dry_run = TRUE)
#' `sources` defaults to the Census source of each sample it is in
#' (census_basic, census_march); `family` to the group's usual family;
#' `stata_type` NA for a float or string column. Parity exceptions are added
#' while the parity check exists (until the cutover). Returns the changed
#' files invisibly.
new_variable <- function(
  variable,
  label,
  group,
  samples,
  after,
  sources = NULL,
  raw = NULL,
  labels = character(0),
  family = NULL,
  stata_type = "integer",
  tolerance = 0,
  stage = "basic",
  parity = file.exists("scripts/check_parity.R"),
  dry_run = FALSE,
  pilot_dir = ".",
  docs_dir = "../code/docs/descriptions"
) {
  if (nchar(label) > 80) {
    stop("label is longer than 80 characters (Stata's limit)")
  }
  # default sources: the Census source of each sample it is in
  sources <- sources %||% c(
    if (grepl("basic", samples)) "census_basic",
    if (grepl("march", samples)) "census_march"
  )
  spec <- list(
    variable = variable,
    label = label,
    group = group,
    family = family %||% unname(scaffold_default_family[group]),
    samples = samples,
    after = after,
    sources = sources,
    raw = raw,
    labels = labels,
    stata_type = stata_type,
    tolerance = as.character(tolerance),
    stage = stage,
    parity = parity
  )
  changed <- scaffold_variable(spec, pilot_dir, docs_dir, dry_run = dry_run)

  # what was written, and what is left to do
  message(if (dry_run) "Would change:" else "Changed:")
  message(paste0("  ", changed, collapse = "\n"))
  message(
    "\nNext:\n",
    "  1. Write each recode function stub (search for '", variable, "' in the files above)\n",
    "     and the short description; add a test in tests/testthat/test-recodes.R.\n",
    "  2. check_registry() (or Rscript scripts/check_registry.R)\n",
    "  3. preview_variable(\"", variable, "\", \"<sample>\", <year>)\n",
    "  4. tar_make(); notes for the .dta files go in variable_caveats.csv\n",
    "     and as a # Notes: block above each function."
  )
  invisible(changed)
}
