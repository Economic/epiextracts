# a copy of the files the scaffold edits, in a temporary folder
scaffold_copy_fun <- function() {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  files <- c(
    "variables.csv",
    "variable_functions.csv",
    "sample_columns.csv",
    "value_labels.csv",
    "parity_metadata_exceptions.csv",
    "R/recode/census_basic/demographics.R",
    "R/recode/census_basic/labor.R",
    "R/recode/census_march.R",
    "tests/testthat/test-recodes.R"
  )
  purrr::walk(files, function(f) {
    dir.create(file.path(dir, dirname(f)), recursive = TRUE, showWarnings = FALSE)
    file.copy(file.path(pilot_dir, f), file.path(dir, f))
  })
  dir.create(file.path(dir, "docs", "shortdesc"), recursive = TRUE)
  dir
}

scaffold_spec <- list(
  variable = "newvar",
  label = "A new variable",
  group = "education",
  family = "education",
  samples = "basic;org;may;march",
  after = "schenrl",
  sources = c("census_basic", "census_march"),
  raw = "peschenr",
  labels = c("0" = "No", "1" = "Yes"),
  stata_type = "integer",
  tolerance = "0",
  stage = "basic",
  parity = TRUE
)

test_that("the scaffold adds a new variable to every registry file", {
  dir <- scaffold_copy_fun()
  scaffold_variable(scaffold_spec, dir, file.path(dir, "docs"))
  r <- read_registry(file.path(dir, "variables.csv"))

  # its row follows --after, with the functions of the sources given
  expect_equal(r$variable[match("schenrl", r$variable) + 1], "newvar")
  row <- r[r$variable == "newvar", ]
  expect_equal(row$label, "A new variable")
  expect_equal(row$fn_census_basic, "recode_newvar")
  expect_equal(row$fn_census_march, "recode_newvar_census_march")
  expect_equal(row$fn_unicon_basic, "unicon_missing")
  # March's order, labels, parity exceptions and the description stub
  march <- attr(r, "sample_columns")$variable
  expect_equal(march[match("schenrl", march) + 1], "newvar")
  labels <- readr::read_csv(file.path(dir, "value_labels.csv"), col_types = "cdc")
  expect_equal(labels$label[labels$variable == "newvar"], c("No", "Yes"))
  exceptions <- readr::read_csv(file.path(dir, "parity_metadata_exceptions.csv"), col_types = "cccc")
  expect_setequal(exceptions$sample[exceptions$variable == "newvar"], c("basic", "org", "may", "march"))
  expect_true(file.exists(file.path(dir, "docs", "shortdesc", "newvar_shortdesc.md")))

  # the stubs stop until written, and the pre-check flags them
  env <- new.env()
  sys.source(file.path(dir, "R/recode/census_basic/demographics.R"), envir = env)
  expect_error(env$recode_newvar(1), "not written yet")
  assign("recode_newvar", env$recode_newvar, envir = globalenv())
  assign("recode_newvar_census_march", env$recode_newvar, envir = globalenv())
  withr::defer(rm(recode_newvar, recode_newvar_census_march, envir = globalenv()))
  # (the copy's docs folder holds only the new description)
  p <- registry_precheck(r, NULL, file.path(dir, "docs", "shortdesc"))
  p <- p[p$variable == "newvar", ]
  expect_setequal(p$check, c("function not written", "short description not written"))
})

test_that("the scaffold refuses an existing variable or an unknown position", {
  dir <- scaffold_copy_fun()
  expect_error(
    scaffold_variable(modifyList(scaffold_spec, list(variable = "age")), dir, file.path(dir, "docs")),
    "already in variables.csv"
  )
  expect_error(
    scaffold_variable(modifyList(scaffold_spec, list(after = "nope")), dir, file.path(dir, "docs")),
    "--after nope"
  )
  # a dry run changes nothing
  before <- readLines(file.path(dir, "variables.csv"))
  scaffold_variable(scaffold_spec, dir, file.path(dir, "docs"), dry_run = TRUE)
  expect_identical(readLines(file.path(dir, "variables.csv")), before)
})

test_that("new_variable() fills the defaults: Census sources, family from the group", {
  dir <- scaffold_copy_fun()
  expect_message(
    new_variable(
      "newvar",
      label = "A new variable",
      group = "employment",
      samples = "basic;org;may;march",
      after = "schenrl",
      parity = FALSE,
      pilot_dir = dir,
      docs_dir = file.path(dir, "docs")
    ),
    "Next:"
  )
  r <- read_registry(file.path(dir, "variables.csv"))
  row <- r[r$variable == "newvar", ]
  expect_equal(row$family, "labor force")
  expect_equal(row$fn_census_basic, "recode_newvar")
  expect_equal(row$fn_census_march, "recode_newvar_census_march")
  expect_equal(row$fn_unicon_may, "unicon_missing")
  expect_error(
    new_variable("x", label = strrep("a", 81), group = "education", samples = "march", after = "age"),
    "longer than 80"
  )
})
