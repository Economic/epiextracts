# Release stamping. Every release file carries the release version: in the
# data label (both formats) and in _dta[note1] (.dta), which epiextractr and
# load_epiextracts read. The file targets write each year's files once,
# unstamped, to cache/files/ ("content" files, rewritten only when that
# year's data change); a cheap step per sample then copies them to the
# release folder with the version. A new release thus restamps every file in
# minutes instead of rewriting them all, and the parity check (which reads
# the content files) reruns nothing.

# The variables' notes (R/write/notes.R) are written here too, not into the content
# files, so a notes change restamps the files instead of rewriting them.

# version written into the content files, replaced when stamping
unstamped_version <- "unstamped"

#' Copy a sample's content files to the release folder with `data_label`
#' (data_label(sample, release_version)) and, in the .dta files, the
#' sample's variable notes (notes_for(variable_notes, sample)). Each file is
#' written to a temporary name, then renamed, so a stopped run never leaves a
#' half-written file.
stamp_release_files <- function(content_files, output_dir, data_label, notes = NULL) {
  fs::dir_create(output_dir)
  out_files <- purrr::map_chr(content_files, function(content) {
    out <- file.path(output_dir, basename(content))
    tmp <- paste0(out, ".tmp")
    if (grepl("\\.dta$", content)) {
      stamp_dta(content, tmp, data_label, notes)
    } else {
      stamp_feather(content, tmp, data_label)
      # release the Arrow table now: R doesn't see its size, so without this
      # each year's table stays in memory (about 1 GB per Basic year; the
      # 2026-11-24 run hit the 16 GB worker cap at the 15th Basic file)
      invisible(gc())
    }
    file.rename(tmp, out)
    out
  })
  # a year that became complete (December data) has an annual file now: its
  # monthly files are superseded, in the content and release folders.
  # Removed after the annual files are written, so a stopped run never
  # leaves a year without files
  remove_superseded_monthly_files(content_files)
  remove_superseded_monthly_files(out_files)
  out_files
}

#' Delete the monthly files (epi_cps<sample>_<year>_<month>.<ext>) of every
#' year that `files` (paths in one folder) holds as an annual file
#' (epi_cps<sample>_<year>.<ext>), in that folder. A partial year's monthly
#' files would otherwise stay next to its annual file once December's data
#' are out: the deploy gate would stop on them (not in the release
#' manifest) and the zips would ship them. Returns the deleted paths
#' (`dry_run = TRUE`: the paths it would delete, deleting nothing).
remove_superseded_monthly_files <- function(files, dry_run = FALSE) {
  # the annual files among `files`: sample, year and format
  annual <- regmatches(basename(files), regexec("^(epi_cps[a-z]+_[0-9]{4})\\.(dta|feather)$", basename(files)))
  annual <- annual[lengths(annual) == 3]
  if (length(annual) == 0) {
    return(character(0))
  }
  dirs <- unique(dirname(files))
  stale <- purrr::map(annual, function(m) {
    # same sample, year and format, with a month: e.g. epi_cpsbasic_2026_11.dta
    pattern <- sprintf("^%s_[0-9]{1,2}\\.%s$", m[2], m[3])
    list.files(dirs, pattern = pattern, full.names = TRUE)
  }) |>
    unlist() |>
    unique()
  if (length(stale) > 0) {
    message(
      if (dry_run) "Dry run: would remove " else "Removing ",
      length(stale), " monthly files superseded by annual files: ",
      paste(basename(stale), collapse = ", ")
    )
    if (!dry_run) file.remove(stale)
  }
  stale
}

#' .feather: the data label is an R attribute in the Arrow schema metadata;
#' everything else (columns, their labels, compression) is copied as is.
stamp_feather <- function(content, out, data_label) {
  table <- arrow::read_feather(content, as_data_frame = FALSE, mmap = TRUE)
  metadata <- table$metadata
  metadata$r$attributes$label <- data_label
  table$metadata <- metadata
  arrow::write_feather(table, out)
  invisible(out)
}

#' .dta (format 117, as R/write/dta.R writes it): a new header label, a new
#' characteristics section (_dta[note1] with the version and the variables'
#' notes), the map's section offsets moved by the change in length, then the
#' data and everything after it copied unchanged, in chunks.
stamp_dta <- function(content, out, data_label, notes = NULL, chunk_bytes = 64e6) {
  con_in <- file(content, "rb")
  on.exit(close(con_in), add = TRUE)
  head_bytes <- readBin(con_in, "raw", 4096)
  stopifnot(identical(rawToChar(head_bytes[29:31]), "117"))
  read_uint <- function(bytes, at, size) {
    sum(as.numeric(bytes[at + seq_len(size) - 1]) * 256^(seq_len(size) - 1))
  }

  # the map: 14 offsets (from the file start) of <stata_dta>, <map>, the 7
  # descriptor sections, <characteristics> is the 9th, <data> the 10th, ...
  map_at <- grepRaw("<map>", head_bytes) + 5
  map <- purrr::map_dbl(0:13, ~ read_uint(head_bytes, map_at + 8 * .x, 8))

  # everything before the data: header, map, descriptors, characteristics
  seek(con_in, 0)
  meta <- readBin(con_in, "raw", map[10])

  # header with the new label (a length byte, then up to 80 bytes)
  label_at <- grepRaw("<label>", meta) + 7
  old_length <- as.integer(meta[label_at])
  new_label <- charToRaw(enc2utf8(data_label))[seq_len(min(80, nchar(data_label, type = "bytes")))]
  header <- c(
    meta[seq_len(label_at - 1)],
    as.raw(length(new_label)),
    new_label,
    meta[(label_at + 1 + old_length):map[2]]
  )
  header_shift <- length(new_label) - old_length

  # the file's variable names (<varnames>: K fields of 33 bytes)
  k <- read_uint(head_bytes, grepRaw("<K>", head_bytes) + 3, 2)
  vars <- purrr::map_chr(seq_len(k), function(i) {
    field <- meta[map[4] + nchar("<varnames>") + (i - 1) * 33 + seq_len(33)]
    rawToChar(field[seq_len(max(0, which(field == as.raw(0))[1] - 1))])
  })

  # a new characteristics section: the version note and the variables' notes
  chars_old <- meta[(map[9] + 1):map[10]]
  chars_new <- c(
    tag("<characteristics>"),
    notes_characteristics(notes, vars, data_label),
    tag("</characteristics>")
  )
  chars_shift <- length(chars_new) - length(chars_old)

  # offsets after the label move by its change; after the characteristics, by both
  new_map <- map
  new_map[2:9] <- map[2:9] + header_shift
  new_map[10:14] <- map[10:14] + header_shift + chars_shift
  map_bytes <- c(tag("<map>"), uint64_bytes(new_map), tag("</map>"))
  map_end <- map[2] + length(tag("<map>")) + 14 * 8 + length(tag("</map>"))

  con_out <- file(out, "wb")
  on.exit(close(con_out), add = TRUE)
  writeBin(c(header, map_bytes, meta[(map_end + 1):map[9]], chars_new), con_out)
  # the data, strls and value labels as they are
  seek(con_in, map[10])
  repeat {
    bytes <- readBin(con_in, "raw", chunk_bytes)
    if (length(bytes) == 0) {
      break
    }
    writeBin(bytes, con_out)
  }
  invisible(out)
}
