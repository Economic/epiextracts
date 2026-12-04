# a tiny raw cache: two Basic months of 2010 and one of 2009
preview_cache_fun <- function() {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  dir.create(file.path(dir, "raw"))
  write_month <- function(year, month, peschenr) {
    arrow::write_parquet(
      tibble::tibble(peage = 20L, prtage = 20L, peschenr = peschenr),
      file.path(dir, "raw", sprintf("%d_%02d.parquet", year, month))
    )
  }
  write_month(2010, 1, c(1L, 2L, 2L, -1L))
  write_month(2010, 2, c(1L, 1L, 2L, 3L))
  write_month(2009, 1, c(2L, 2L, 2L, 2L))
  dir
}

test_that("a preview computes one variable on cached months and summarises it", {
  cache <- preview_cache_fun()
  p <- preview_variable(
    "schenrl",
    "basic",
    2010,
    registry = registry,
    recode_functions = recode_functions,
    context = list(telework_files = character(0)),
    value_labels = value_labels,
    cache_dir = cache
  )
  # -1 becomes missing; 3 has no meaning in recode_schenrl either
  expect_equal(p$by_month$n, c(4, 4))
  expect_equal(p$by_month$n_missing, c(1, 1))
  expect_equal(p$values$n[p$values$value %in% 1], 3)
  expect_true(all(c("peschenr", "schenrl") %in% names(p$crosstab)))
  # January compared with January 2009 (everyone not enrolled)
  expect_equal(p$previous$year, c(2009, 2010))
  expect_output(print(p), "schenrl, basic 2010")
})

test_that("a preview of months without cached files says so", {
  cache <- preview_cache_fun()
  expect_error(
    preview_variable(
      "schenrl",
      "basic",
      2011,
      registry = registry,
      recode_functions = recode_functions,
      context = list(telework_files = character(0)),
      value_labels = value_labels,
      cache_dir = cache
    ),
    "no cached basic files for 2011"
  )
})
