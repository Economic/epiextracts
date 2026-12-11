projection_file <- file.path(repo_dir, "config/cpi_projection.yml")
cpi <- cpi_annual_fun(projection_file)

test_that("actual chained CPI-U values pass through and only later years are projected", {
  actual <- realtalk::c_cpi_u_extended_annual
  expect_equal(cpi$price_index[cpi$year %in% actual$year], stata_round(actual$c_cpi_u_extended, 1))
  # one projected year per CBO level past the last actual year
  cbo_years <- as.integer(names(yaml::read_yaml(projection_file)$cbo_c_cpi_u))
  expect_equal(max(cpi$year), max(c(actual$year, cbo_years)))
  expect_true(all(seq(max(actual$year) + 1, max(cpi$year)) %in% cpi$year))
  expect_false(anyNA(cpi$price_index))
})

test_that("wage limits are $0.50 and $100 in 1989 dollars", {
  bounds <- build_wage_bounds(cpi)
  expect_equal(bounds$wage_lower[bounds$year == 1989], 0.50)
  expect_equal(bounds$wage_upper[bounds$year == 1989], 100)
  # chained CPI-U is CPI-U-RS before 2000, so early limits match Stata's
  expect_equal(bounds$wage_upper[bounds$year == 1973], 38.76)
  expect_equal(bounds$wage_upper[bounds$year == 2025], 234.82)
})

test_that("a year with wages but no price index stops the build", {
  expect_error(build_wage_bounds(cpi, c(2025L, max(cpi$year) + 1L)), "No price index")
  expect_silent(build_wage_bounds(cpi, 1973:max(cpi$year)))
})

test_that("Stata's CPI-U-RS limits are rebuilt for parity, and the shared range is the narrower one", {
  stata <- build_wage_bounds(cpi_u_rs_annual_fun(
    file.path(config$paths$suppdata, "cpiurs_extended.csv"),
    projection_file
  ))
  # values from documentation/docs/misc/extremewages.csv (Stata)
  expect_equal(stata$wage_upper[stata$year == 1962], 26.98)
  expect_equal(stata$wage_upper[stata$year == 2026], 260.22)
  shared <- shared_wage_bounds(build_wage_bounds(cpi), stata)
  expect_equal(shared$upper[shared$year == 2025], 234.82)
  expect_equal(shared$lower[shared$year == 2025], 1.26)
})

test_that("config and release metadata resolve", {
  expect_true(dir.exists(config$paths$dictionaries))
  # the year range ends at the latest month in release.yml
  latest <- yaml::read_yaml(file.path(repo_dir, "config/release.yml"))$latestdata
  release <- read_release_month(file.path(repo_dir, "config/release.yml"))
  expect_equal(max(pipeline_years(config, release)), as.integer(substr(latest, 1, 4)))
  # release values stay out of config, so a release doesn't rebuild every target
  expect_false(any(
    c("latest_year", "latest_month", "years", "workers", "docs_worker_tasks_max") %in% names(config)
  ))
  expect_match(
    data_label("basic", read_release_version(file.path(repo_dir, "config/release.yml"))),
    "^EPI CPS Basic Monthly Extracts, Version [0-9]{4}\\.[0-9]+\\.[0-9]+$"
  )
})
