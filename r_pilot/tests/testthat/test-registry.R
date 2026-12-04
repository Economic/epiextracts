test_that("every registry function exists and there are no dependency cycles", {
  all_fns <- unlist(registry[, paste0("fn_", registry_sources(registry))], use.names = FALSE)
  expect_length(recode_functions, length(unique(all_fns)))
  for (stage in unique(registry$stage)) {
    expect_setequal(
      stage_order(registry, recode_functions, stage),
      registry$variable[registry$stage == stage]
    )
  }
})

test_that("exported variables have a label, samples and a tolerance", {
  exported <- dplyr::filter(registry, export)
  expect_true(all(exported$label != ""))
  expect_true(all(exported$samples %in% c("basic;org;may", "basic;org;may;march", "march")))
  expect_true(all(exported$tolerance %in% c(0, 0.01)))
})

test_that("table-kind variables declare the columns they read", {
  tables <- dplyr::filter(registry, kind == "table")
  expect_true(all(tables$depends != ""))
  # every declared column is computed by the registry
  expect_true(all(unlist(strsplit(tables$depends, ";")) %in% registry$variable))
})

test_that("value labels only cover exported variables and override sets", {
  expect_true(all(
    value_labels$variable %in%
      c(registry$variable[registry$export], value_label_overrides$label_set)
  ))
  expect_false(any(duplicated(value_labels[, c("variable", "value")])))
})

test_that("every raw column exists in at least one dictionary the configured years use", {
  years <- pipeline_years(config, read_release_month(file.path(repo_dir, "config/release.yml")))
  years <- years[years >= census_first_year]
  dicts <- purrr::map(years, \(y) purrr::map_chr(1:12, ~ select_dictionary(y, .x))) |>
    unlist() |>
    unique()
  dict_columns <- purrr::map(
    dicts,
    ~ parse_dictionary(file.path(config$paths$dictionaries, paste0(.x, ".dct")))$varname
  ) |>
    unlist()
  # reweight-only columns come from the reweight dictionaries, telework ones from the supplement
  rw_columns <- parse_dictionary(file.path(
    config$paths$dictionaries,
    "reweights",
    "rw0001.dct"
  ))$varname
  tw_columns <- parse_dictionary(file.path(config$paths$dictionaries, "twoct2022.dct"))$varname
  raw <- registry_raw_columns(registry, recode_functions)
  expect_equal(setdiff(raw, c(dict_columns, rw_columns, tw_columns)), character(0))
})

test_that("export columns follow registry order and exclude intermediates", {
  basic <- export_columns(registry, "basic")
  expect_false(any(c("raw_age", "ptwk", "ptdtrace") %in% basic))
  # indcode is exported everywhere, just before the classifications
  expect_equal(basic[match("indcode", basic) + 1], "ind70")
  expect_equal(basic, registry$variable[registry$export & grepl("basic", registry$samples)])
  expect_equal(export_columns(registry, "org"), basic)
})

test_that("Unicon-era raw columns are all u_-prefixed Unicon columns", {
  raw <- registry_raw_columns(registry, recode_functions, "unicon_basic")
  expect_true(all(startsWith(raw, "u_")))
  # and the Census era reads none of them
  expect_false(any(startsWith(
    registry_raw_columns(registry, recode_functions, "census_basic"),
    "u_"
  )))
})

test_that("a source without a row gets the missing-values placeholder", {
  expect_setequal(
    registry_sources(registry),
    c("census_basic", "unicon_basic", "unicon_may", "census_march", "unicon_march")
  )
  fn_columns <- registry[, paste0("fn_", registry_sources(registry))]
  expect_false(anyNA(fn_columns))
  # a two-variable registry with month's Unicon rows left out
  dir <- withr::local_tempdir()
  readr::write_csv(
    registry[
      1:2,
      c(
        "variable",
        "family",
        "group",
        "stage",
        "kind",
        "depends",
        "export",
        "samples",
        "tolerance",
        "stata_type",
        "label"
      )
    ],
    file.path(dir, "variables.csv")
  )
  functions <- tibble::tibble(
    variable = c("year", "year", "month"),
    source = c("census_basic", "unicon_basic", "census_basic"),
    fn = c("recode_survey_year", "recode_survey_year", "recode_survey_month")
  )
  readr::write_csv(functions, file.path(dir, "variable_functions.csv"))
  small <- read_registry(file.path(dir, "variables.csv"))
  expect_equal(small$fn_unicon_basic[small$variable == "month"], "unicon_missing")
  expect_equal(small$fn_census_basic[small$variable == "month"], "recode_survey_month")
  # a misspelt source, or a duplicated row, is refused
  readr::write_csv(
    dplyr::bind_rows(functions, tibble::tibble(variable = "year", source = "censusbasic", fn = "x")),
    file.path(dir, "variable_functions.csv")
  )
  expect_error(read_registry(file.path(dir, "variables.csv")), "unknown sources: censusbasic")
  readr::write_csv(
    dplyr::bind_rows(functions, functions[1, ]),
    file.path(dir, "variable_functions.csv")
  )
  expect_error(read_registry(file.path(dir, "variables.csv")), "two rows for: year census_basic")
})

test_that("March has its own column order, join keys and notes", {
  march <- export_columns(registry, "march", 2014)
  expect_length(march, 166)
  expect_true(all(c("hserial", "asecwgt", "redesign", "indcode") %in% march))
  expect_false(any(c("hhid", "basicwgt", "weekpay") %in% march))
  # the state columns swap in 1977-2000
  expect_lt(
    match("statefips", export_columns(registry, "march", 1990)),
    match("division", export_columns(registry, "march", 1990))
  )
  expect_true(all(sample_join_keys("march") %in% march))
  # 1998-2000 start with statecensus, which carries hg_st60's full state names
  expect_equal(export_columns(registry, "march", 1999)[1], "statecensus")
  expect_equal(export_columns(registry, "march", 2001)[1], "year")
  labels_1999 <- sample_value_labels(value_labels, "march", 1999)
  expect_equal(
    labels_1999$label[labels_1999$variable == "statecensus" & labels_1999$value == 14],
    "Massachusetts"
  )
  expect_equal(sum(labels_1999$variable == "statecensus"), 51)
  expect_identical(sample_value_labels(value_labels, "march", 2001), value_labels)
  expect_identical(sample_value_labels(value_labels, "basic", 1999), value_labels)
  # the hand-written caveats name exported variables and known samples
  caveats <- readr::read_csv(
    file.path(pilot_dir, "variable_caveats.csv"),
    col_types = "ccc",
    na = ""
  )
  expect_true(all(caveats$variable %in% registry$variable[registry$export]))
  expect_true(all(
    unlist(strsplit(stats::na.omit(caveats$samples), ";")) %in% c("basic", "org", "may", "march")
  ))
  expect_false(anyDuplicated(caveats) > 0)
})

test_that("each sample's config leaves out the other samples' settings", {
  basic <- sample_config(config, "basic")
  march <- sample_config(config, "march")
  expect_false(any(c("march_first_year", "may_years") %in% names(basic)))
  expect_false(any(c("unicon_march", "census_march", "unicon_may") %in% names(basic$paths)))
  expect_false(any(c("first_year", "skip_months", "reweight_years") %in% names(march)))
  expect_false("raw_ascii" %in% names(march$paths))
  # shared settings stay in every view
  expect_equal(march$paths$cache, basic$paths$cache)
})

test_that("each sample's recode functions are a function targets can follow", {
  basic_set <- recode_function_set(registry, c("census_basic", "unicon_basic"))
  march_set <- recode_function_set(registry, c("unicon_march", "census_march"))
  # its body names every function of its sources, so targets tracks each one (and their helpers)
  expect_setequal(
    codetools::findGlobals(basic_set, merge = FALSE)$variables,
    unique(c(registry$fn_census_basic, registry$fn_unicon_basic))
  )
  expect_false("recode_a_earnhour_census_march" %in% names(basic_set()))
  expect_true("recode_a_earnhour_census_march" %in% names(march_set()))
  # the computation uses only the set's own sources
  expect_equal(attr(march_set(), "sources"), c("unicon_march", "census_march"))
  expect_setequal(
    registry_raw_columns(registry, march_set(), "census_march"),
    registry_raw_columns(registry, recode_functions, "census_march")
  )
})

test_that("registry slices keep what each step reads", {
  recode <- registry_slice(registry, "recode")
  expect_false(any(c("label", "tolerance", "stata_type", "family", "group") %in% names(recode)))
  expect_true(all(c("stage", "kind", "depends", "fn_census_basic") %in% names(recode)))
  expect_false("label" %in% names(registry_slice(registry, "parity")))
  expect_true(all(c("label", "stata_type") %in% names(registry_slice(registry, "files"))))
  # the March column order travels with every slice
  expect_identical(
    export_columns(registry_slice(registry, "parity"), "march", 2014),
    export_columns(registry, "march", 2014)
  )
  # every exported variable has a docs group
  expect_true(all(registry$group[registry$export] != ""))
})

test_that("every pipeline.yml setting is either one sample's or deliberately shared", {
  raw <- yaml::read_yaml(file.path(repo_dir, "config/pipeline.yml"))
  # settings outside `config` (worker tuning, output folders) don't count
  top <- setdiff(names(raw), c(worker_setting_names, "output_dir", "docs_dir"))
  listed <- c(unlist(purrr::map(sample_settings, "top")), shared_settings$top)
  expect_setequal(top, listed)
  paths <- names(raw$paths)
  expect_setequal(paths, c(unlist(purrr::map(sample_settings, "paths")), shared_settings$paths))
})

test_that("the registry pre-check finds no problems in the registry files", {
  # raw columns are checked against the cache when a build has made one
  source_columns <- cached_source_columns(config$paths$cache)
  problems <- registry_precheck(
    registry,
    source_columns,
    file.path(repo_dir, "code/docs/descriptions/shortdesc")
  )
  expect_equal(nrow(problems), 0, info = paste(problems$check, problems$variable, problems$detail))
})

test_that("the registry pre-check catches common mistakes", {
  # a column only one source has: lfstat's Census function reads pemlr
  source_columns <- tibble::tibble(
    source = registry_sources(registry),
    column = "placeholder"
  ) |>
    dplyr::bind_rows(tibble::tibble(source = "census_basic", column = "pemlr"))
  shortdesc_dir <- file.path(repo_dir, "code/docs/descriptions/shortdesc")

  # an undefined function, named in variable_functions.csv
  r <- registry
  r$fn_census_basic[r$variable == "age"] <- "recode_age_typo"
  p <- registry_precheck(r, NULL, shortdesc_dir)
  expect_equal(p$detail[p$check == "function not defined"], "recode_age_typo")

  # a misspelt raw column, read by no source that runs the function
  recode_lfstat_typo <<- function(pemlrr) pemlrr
  withr::defer(rm(recode_lfstat_typo, envir = globalenv()))
  r <- registry
  r$fn_census_basic[r$variable == "lfstat"] <- "recode_lfstat_typo"
  p <- registry_precheck(r, source_columns, shortdesc_dir)
  expect_true("pemlrr" %in% p$detail[p$check == "raw column in no source"])

  # a March variable without a place in March's column order
  r <- registry
  attr(r, "sample_columns") <- dplyr::filter(attr(r, "sample_columns"), variable != "asecwgt")
  p <- registry_precheck(r, NULL, shortdesc_dir)
  expect_equal(p$variable[p$check == "missing from sample_columns.csv"], "asecwgt")
})
