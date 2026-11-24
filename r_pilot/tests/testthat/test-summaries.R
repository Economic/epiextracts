test_that("a year's summary has monthly stats, yearly values and key duplicates", {
  x <- tibble::tibble(year = 2020L, month = c(1L, 1L, 2L, 2L), hrhhid = c("a", "b", "a", "b"),
                      pulineno = 1, wage = c(10, 20, NA, 30), s = c("x", "", "y", "y"))
  out <- summarise_year(x, "basic")
  expect_equal(nrow(out), 1)
  m <- summary_table(out, "months")
  w <- m[m$variable == "wage", ]
  expect_equal(w$n_missing, c(0L, 1L))
  expect_equal(w$min, c(10, 30))
  expect_equal(w$max, c(20, 30))
  expect_equal(w$mean, c(15, 30))
  # text variables: missing counts only
  expect_true(all(is.na(m$mean[m$variable == "s"])))
  v <- summary_table(out, "variables")
  expect_equal(v$n_distinct[v$variable == "wage"], 3L)
  expect_equal(v$values[[which(v$variable == "s")]], c("x", "y"))
  expect_equal(v$constant_value[v$variable == "pulineno"], "1")
  k <- summary_table(out, "keys")
  # the same household and person in different months is not a duplicate
  expect_equal(k$n_duplicate, c(0L, 0L))
  expect_equal(k$keys[1], "year, month, hrhhid, pulineno")
})

test_that("variables with many distinct values keep only their count", {
  x <- tibble::tibble(year = 2020L, month = 1L, wgt = seq_len(max_kept_values + 1) / 3)
  v <- summary_table(summarise_year(x, "basic"), "variables")
  expect_null(v$values[[which(v$variable == "wgt")]])
  expect_equal(v$n_distinct[v$variable == "wgt"], max_kept_values + 1L)
})
