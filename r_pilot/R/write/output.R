# Writing extracts: exported columns in registry order, with variable labels,
# value labels and the dataset label, as .feather and as Stata .dta (R/write/dta.R),
# so both carry the same values and metadata as the Stata-made extracts.

#' Store a numeric column as the published files do: whole numbers as
#' integers, other values at float precision (Stata's float, which the
#' published .dta and the .feather made from it hold). Keeps the .dta and
#' .feather values identical. A variable the scripts create as an integer
#' type (`integer`) whose whole numbers don't fit a long is a double in
#' Stata, so it keeps full precision (e.g. Unicon's 9451204315 code in March
#' 1963 faminc); so does a column listed in double_storage (`keep_double`).
store_values <- function(x, integer = FALSE, keep_double = FALSE) {
  if (!is.numeric(x)) {
    return(x)
  }
  v <- x[!is.na(x)]
  whole <- all(v == round(v))
  if (whole && all(abs(v) < .Machine$integer.max)) {
    return(as.integer(x))
  }
  if ((whole && integer) || keep_double) {
    return(as.numeric(x))
  }
  float_round(x)
}

# Columns Stata happened to store as double. `replace` on a variable created
# as byte promotes it as it meets values in row order: a large whole number
# first makes it long, and a later value with cents then makes it double; a
# value with cents first makes it float. The row order there follows the
# geocode merge's unstable sort, so the published files are the record.
double_storage <- tibble::tribble(
  ~sample, ~year, ~variable,
  "march", 2011,  "spmresources",
  "march", 2011,  "spmfedtax"
)

#' Select, store and label one sample's exported columns.
label_extract <- function(data, registry, value_labels, sample, label) {
  columns <- export_columns(registry, sample, unique(data$year))
  var_labels <- sample_labels(registry, sample)
  value_labels <- sample_value_labels(value_labels, sample, unique(data$year))
  integer_vars <- registry$variable[registry[["stata_type"]] %in% "integer"]
  keep_double <- double_storage$variable[
    double_storage$sample == sample & double_storage$year %in% unique(data$year)
  ]
  data <- data[, columns]
  for (v in columns) {
    data[[v]] <- store_values(data[[v]], v %in% integer_vars, v %in% keep_double)
    labels <- value_labels[value_labels$variable == v, ]
    # value labels where defined (same storage type as the column), then the variable label
    if (nrow(labels) > 0) {
      values <- if (is.integer(data[[v]])) as.integer(labels$value) else labels$value
      data[[v]] <- haven::labelled(data[[v]], labels = stats::setNames(values, labels$label))
    }
    attr(data[[v]], "label") <- var_labels[[v]]
  }
  attr(data, "label") <- label
  data
}

#' One sample's variable notes (build_variable_notes(), R/write/notes.R).
notes_for <- function(notes, sample) notes[notes$sample == sample, ]

#' Write one year's labelled extract as .feather or .dta: one annual file, or
#' one file per month for a partial year (epi_cps<sample>_<year>_<month>.<ext>,
#' as Stata does). The variables' notes are written when stamping (R/write/stamp.R); `uncompressed`
#' lists the wages-stage variables, which Stata's annual files store as float
#' (see write_stata_dta()). A partial year's monthly files are compressed
#' after the wage adjustments (create_extracts.ado), so there they shrink too.
write_extract <- function(
  data,
  sample,
  output_dir,
  spec,
  format = c("feather", "dta"),
  notes = NULL,
  uncompressed = character(0),
  integer_vars = character(0)
) {
  format <- match.arg(format)
  # no file for years without the sample (ORG before 1979)
  if (nrow(data) == 0) {
    return(character(0))
  }
  write_file <- function(d, file) {
    fs::dir_create(fs::path_dir(file))
    if (format == "feather") {
      arrow::write_feather(d, file)
    } else {
      write_stata_dta(d, file, notes, uncompressed = uncompressed, integer_vars = integer_vars)
    }
    file
  }
  yr <- spec$year
  if (spec$partial) {
    uncompressed <- character(0)
  }
  if (!spec$partial) {
    return(write_file(data, file.path(output_dir, sprintf("epi_cps%s_%d.%s", sample, yr, format))))
  }
  purrr::map_chr(
    sort(unique(data$month)),
    ~ {
      # filtering keeps the column labels; the data label is copied over
      month_data <- data[data$month == .x, ]
      attr(month_data, "label") <- attr(data, "label")
      write_file(
        month_data,
        file.path(output_dir, sprintf("epi_cps%s_%d_%d.%s", sample, yr, .x, format))
      )
    }
  )
}

create_csv <- function(data, file) {
  fs::dir_create(fs::path_dir(file))
  readr::write_csv(data, file)
  file
}
