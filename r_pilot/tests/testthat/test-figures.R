# Figure data (R/docs/figures.R): which sample-years feed each figure

test_that("each sample-year feeds only the figures that use it", {
  d <- tibble::tibble(
    year = 1975,
    age = c(30, 40),
    female = c(0, 1),
    emp = 1,
    pubsec = c(1, 0),
    selfemp = 0,
    selfinc = 0,
    pubfed = 0,
    pubst = 0,
    publoc = 0,
    educ = 2,
    veteran = 0,
    hispanic = 0,
    wbho = 1,
    wbhao = 1,
    wbo_only = 1,
    wbho_only = 1,
    ptecon = NA,
    lfstat = 1,
    wage = 10,
    wage_noadj = 10,
    wageotc = 10,
    paidhre = 1,
    tc_weekpay = 0,
    unmem = 0,
    union = 0,
    basicwgt = c(1, 3)
  )
  may <- figure_summaries_year(d, "may")
  # May 1975 feeds the May-then-Basic figures, the wage figures and union, not Basic-only ones
  expect_true(all(c("pubsec", "educ", "wage", "union") %in% may$figure))
  expect_false(any(c("lfstat", "emp", "multjobs") %in% may$figure))
  pubsec <- may$data[[which(may$figure == "pubsec")]]
  expect_equal(pubsec$pubsec[pubsec$female == 0], 100)
  # a year outside every range feeds nothing
  expect_equal(nrow(figure_summaries_year(dplyr::mutate(d, year = 1990), "may")), 0)
})

test_that("figures stop at the last complete year", {
  expect_equal(figure_end_year(list(latest_year = 2026L, latest_month = 10L)), 2025L)
  expect_equal(figure_end_year(list(latest_year = 2026L, latest_month = 12L)), 2026L)
})

test_that("Stata's weighted median", {
  expect_equal(weighted_median(c(1, 2, 3), c(1, 1, 1)), 2)
  # cumulative weight lands exactly on half: average with the next value
  expect_equal(weighted_median(c(1, 2, 3, 4), c(1, 1, 1, 1)), 2.5)
  expect_equal(weighted_median(c(5, 1, NA), c(1, 3, 1)), 1)
})
