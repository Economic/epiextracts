# File check (Phase 7 stage 3, C11): each stamped release file, read back
# from disk (headers only), must carry what the pipeline meant to write:
# the release's data label, the registry's columns in order with their
# variable labels, the value labels, the variables' notes, and the same rows
# and storage types as its unstamped content file (cache/files/). Catches
# bugs in the .dta writer and in stamping, which the summaries can't see.

#' The year in a release file name (epi_cps<sample>_<year>[_<month>].<ext>).
release_file_year <- function(path) {
  as.integer(sub("^epi_cps[a-z]+_([0-9]{4}).*$", "\\1", basename(path)))
}

#' What one stamped file should hold, compared with what it holds. Returns
#' one row per mismatch: file, check, variable, expected, found (none when
#' the file is as intended).
release_file_problems <- function(
  path,
  sample,
  registry,
  value_labels,
  notes,
  data_label,
  content_dir
) {
  file <- basename(path)
  year <- release_file_year(path)
  content <- file.path(content_dir, file)
  problem <- function(check, variable, expected, found) {
    tibble::tibble(
      file = file,
      check = check,
      variable = variable,
      expected = as.character(expected),
      found = as.character(found)
    )
  }
  # every listed difference in one table (empty when they all match)
  compare <- function(check, variable, expected, found) {
    differs <- dplyr::coalesce(expected != found, TRUE) & !(is.na(expected) & is.na(found))
    problem(check, variable[differs], expected[differs], found[differs])
  }

  # the registry's columns for this sample and year, in order
  columns <- export_columns(registry, sample, year)

  if (grepl("\\.feather$", file)) {
    # .feather: the schema's data label and columns, and the content file's
    # rows. Opened as datasets, so only the schema and row counts are read:
    # read_feather() decompresses the whole table (about 1.4 GB for 1982),
    # which built up across the year files until the worker hit its cap
    # (2026-12-03)
    table <- arrow::open_dataset(path, format = "arrow")
    rows <- nrow(arrow::open_dataset(content, format = "arrow"))
    return(dplyr::bind_rows(
      compare("data label", "(file)", data_label, table$schema$metadata$r$attributes$label %||% NA),
      compare("rows", "(file)", rows, nrow(table)),
      compare(
        "column order",
        "(file)",
        paste(columns, collapse = " "),
        paste(names(table), collapse = " ")
      )
    ))
  }

  # .dta: the header, the content file's header and the value-label tables
  meta <- read_dta_metadata(path)
  content_meta <- read_dta_metadata(content)
  vars <- meta$variables

  # the value-label sets meant for this year's columns, under the writer's
  # set names (write_stata_dta(): mocc10's is occ_lab)
  label_sets <- sample_value_labels(value_labels, sample, year) |>
    dplyr::filter(variable %in% columns) |>
    dplyr::mutate(label_name = dplyr::if_else(variable == "mocc10", "occ_lab", variable))
  set_of <- function(d) {
    d |>
      dplyr::arrange(label_name, value) |>
      dplyr::summarise(
        labels = paste0(as.integer(value), "=", label, collapse = "; "),
        .by = label_name
      )
  }
  sets <- dplyr::full_join(
    set_of(label_sets),
    set_of(read_dta_value_labels(path)),
    by = "label_name",
    suffix = c("_expected", "_found")
  )

  # the notes: the version note (_dta note1), then the variables' notes for
  # this file's columns, numbered as the notes table has them
  expected_notes <- dplyr::bind_rows(
    tibble::tibble(variable = "_dta", note = 1L, text = data_label),
    dplyr::filter(
      notes %||% tibble::tibble(variable = character(), note = integer(), text = character()),
      variable %in% columns
    ) |>
      dplyr::select(variable, note, text)
  )
  notes_joined <- dplyr::full_join(
    expected_notes,
    meta$notes,
    by = c("variable", "note"),
    suffix = c("_expected", "_found")
  )

  # labels as the writer stores them (at most 80 bytes)
  expected_labels <- unname(sample_labels(registry, sample)[columns])
  dplyr::bind_rows(
    compare("data label", "(file)", data_label, meta$data_label),
    compare("rows", "(file)", content_meta$n, meta$n),
    compare(
      "column order",
      "(file)",
      paste(columns, collapse = " "),
      paste(vars$variable, collapse = " ")
    ),
    # per-variable checks need the same columns; column order reports otherwise
    if (identical(vars$variable, columns)) {
      dplyr::bind_rows(
        compare("storage type", vars$variable, content_meta$variables$type, vars$type),
        compare("variable label", vars$variable, substr(expected_labels, 1, 80), vars$label),
        compare(
          "value-label name",
          vars$variable,
          dplyr::if_else(
            columns %in% label_sets$variable,
            dplyr::if_else(columns == "mocc10", "occ_lab", columns),
            ""
          ),
          vars$value_label
        )
      )
    },
    compare("value labels", sets$label_name, sets$labels_expected, sets$labels_found),
    compare(
      "note",
      paste0(notes_joined$variable, " note", notes_joined$note),
      notes_joined$text_expected,
      notes_joined$text_found
    )
  )
}

#' File check: every stamped file of one sample (`files`, a *_release target)
#' holds what the pipeline meant to write (release_file_problems()). Fails
#' with the first mismatches; returns the files checked per format.
check_release_files <- function(
  files,
  sample,
  registry,
  value_labels,
  notes,
  data_label,
  content_dir
) {
  problems <- purrr::map(
    files,
    ~ release_file_problems(.x, sample, registry, value_labels, notes, data_label, content_dir)
  ) |>
    dplyr::bind_rows()
  if (nrow(problems) > 0) {
    shown <- utils::head(problems, 20)
    stop(
      "Validation failed\nrelease files hold what the pipeline meant to write: ",
      nrow(problems),
      " mismatches in ",
      dplyr::n_distinct(problems$file),
      " ",
      sample,
      " files; first ones:\n",
      paste0(
        "  ",
        shown$file,
        " ",
        shown$check,
        " ",
        shown$variable,
        ": expected '",
        substr(shown$expected, 1, 60),
        "', found '",
        substr(shown$found, 1, 60),
        "'",
        collapse = "\n"
      ),
      call. = FALSE
    )
  }
  tibble::tibble(sample = sample, format = tools::file_ext(files)) |>
    dplyr::summarise(files = dplyr::n(), .by = c(sample, format))
}
