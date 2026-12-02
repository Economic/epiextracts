# a small labelled extract, written unstamped as the file targets do
stamp_fixture <- function(dir) {
  d <- tibble::tibble(year = c(2025L, 2026L), wage = c(12.5, NA), name = c("a", "bb"))
  d$year <- haven::labelled(d$year, labels = c(first = 2025L), label = "Year")
  attr(d$wage, "label") <- "Hourly wage"
  attr(d, "label") <- data_label("basic", unstamped_version)
  notes <- tibble::tibble(variable = "wage", note = 1L, text = "an old note")
  list(dta = write_stata_dta(d, file.path(dir, "epi_cpsbasic_2025.dta"), notes), feather = {
    arrow::write_feather(d, file.path(dir, "epi_cpsbasic_2025.feather"))
    file.path(dir, "epi_cpsbasic_2025.feather")
  })
}

test_that("stamping sets the data label, note1 and the notes, and nothing else changes", {
  content <- withr::local_tempdir()
  release <- withr::local_tempdir()
  files <- stamp_fixture(content)
  # labels longer and shorter than the unstamped one both shift the offsets correctly
  for (version in c("2026.12.10", "2027.1.8")) {
    label <- data_label("basic", version)
    # the notes replace the file's own; a variable the file lacks is skipped
    notes <- tibble::tibble(
      variable = c("wage", "wage", "year", "missing"),
      note = c(1L, 2L, 1L, 1L),
      text = c("first", "second", "a year note", "dropped")
    )
    out <- stamp_release_files(c(files$feather, files$dta), release, label, notes)
    expect_equal(basename(out), basename(c(files$feather, files$dta)))

    # .dta: label, _dta[note1] and notes stamped; variables and values unchanged
    stamped <- read_dta_metadata(out[2])
    original <- read_dta_metadata(files$dta)
    expect_equal(stamped$data_label, label)
    expect_equal(stamped$notes$text[stamped$notes$variable == "_dta"], label)
    expect_equal(stamped$variables, original$variables)
    expect_equal(
      stamped$notes[stamped$notes$variable != "_dta", ],
      notes[1:3, ],
      ignore_attr = TRUE
    )
    a <- haven::read_dta(files$dta)
    b <- haven::read_dta(out[2])
    expect_equal(attr(b, "label"), label)
    attr(a, "label") <- attr(b, "label") <- attr(a, "notes") <- attr(b, "notes") <- NULL
    expect_identical(a, b)

    # .feather: the table label stamped, columns and their labels unchanged
    fa <- arrow::read_feather(files$feather)
    fb <- arrow::read_feather(out[1])
    expect_equal(attr(fb, "label"), label)
    attr(fa, "label") <- attr(fb, "label") <- NULL
    expect_identical(fa, fb)
  }
  # no temporary files left behind
  expect_false(any(grepl("\\.tmp$", list.files(release))))
})
