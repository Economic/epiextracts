# Release stamping. Every release file carries the release version: in the
# data label (both formats) and in _dta[note1] (.dta), which epiextractr and
# load_epiextracts read. The file targets write each year's files once,
# unstamped, to cache/files/ ("content" files, rewritten only when that
# year's data change); a cheap step per sample then copies them to the
# release folder with the version. A new release thus restamps every file in
# minutes instead of rewriting them all, and the parity gate (which reads the
# content files) reruns nothing.

# version written into the content files, replaced when stamping
unstamped_version <- "unstamped"

#' Copy a sample's content files to the release folder with `data_label`
#' (data_label(sample, release_version)). Each file is written to a temporary
#' name, then renamed, so a stopped run never leaves a half-written file.
stamp_release_files <- function(content_files, output_dir, data_label) {
  fs::dir_create(output_dir)
  purrr::map_chr(content_files, function(content) {
    out <- file.path(output_dir, basename(content))
    tmp <- paste0(out, ".tmp")
    if (grepl("\\.dta$", content)) {
      stamp_dta(content, tmp, data_label)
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

#' .dta (format 117, as R/dta.R writes it): a new header label and
#' _dta[note1], the map's section offsets moved by the change in length, then
#' the data and everything after it copied unchanged, in chunks.
stamp_dta <- function(content, out, data_label, chunk_bytes = 64e6) {
  con_in <- file(content, "rb")
  on.exit(close(con_in), add = TRUE)
  head_bytes <- readBin(con_in, "raw", 4096)
  stopifnot(identical(rawToChar(head_bytes[29:31]), "117"))
  read_uint <- function(bytes, at, size) sum(as.numeric(bytes[at + seq_len(size) - 1]) * 256^(seq_len(size) - 1))

  # the map: 14 offsets (from the file start) of <stata_dta>, <map>, the 7
  # descriptor sections, <characteristics> is the 9th, <data> the 10th, ...
  map_at <- grepRaw("<map>", head_bytes) + 5
  map <- vapply(0:13, function(i) read_uint(head_bytes, map_at + 8 * i, 8), numeric(1))

  # everything before the data: header, map, descriptors, characteristics
  seek(con_in, 0)
  meta <- readBin(con_in, "raw", map[10])

  # header with the new label (a length byte, then up to 80 bytes)
  label_at <- grepRaw("<label>", meta) + 7
  old_length <- as.integer(meta[label_at])
  new_label <- charToRaw(enc2utf8(data_label))[seq_len(min(80, nchar(data_label, type = "bytes")))]
  header <- c(meta[seq_len(label_at - 1)], as.raw(length(new_label)), new_label,
              meta[(label_at + 1 + old_length):map[2]])
  header_shift <- length(new_label) - old_length

  # characteristics with _dta[note1] replaced: <ch> length varname[33] charname[33] contents </ch>
  chars_old <- meta[(map[9] + 1):map[10]]
  open_tag <- nchar("<characteristics>")
  pieces <- list(chars_old[seq_len(open_tag)])
  at <- open_tag + 1
  while (identical(rawToChar(chars_old[at + 0:3]), "<ch>")) {
    len <- read_uint(chars_old, at + 4, 4)
    whole <- chars_old[at:(at + 8 + len + 4)]
    body <- chars_old[at + 8 + seq_len(len) - 1]
    field <- function(b) rawToChar(b[seq_len(max(0, which(b == as.raw(0))[1] - 1))])
    is_version_note <- field(body[1:33]) == "_dta" && field(body[34:66]) == "note1"
    pieces[[length(pieces) + 1]] <- if (is_version_note) characteristic_bytes("_dta", "note1", data_label) else whole
    at <- at + 8 + len + 5
  }
  pieces[[length(pieces) + 1]] <- chars_old[at:length(chars_old)]
  chars_new <- unlist(pieces)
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
    if (length(bytes) == 0) break
    writeBin(bytes, con_out)
  }
  invisible(out)
}
