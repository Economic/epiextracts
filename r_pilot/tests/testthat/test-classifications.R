# Coverage of the Census industry and occupation code lists: every code in a
# 2003+ list maps to a major industry (mind16) or major occupation (mocc10)
# in a month of its era. When Census introduces a new list (e.g. ind27),
# add its label set and a month of its era here (PIPELINE.md, "When Census
# changes industry or occupation codes").

# label set, and a year-month in the years it is used
industry_eras <- tibble::tribble(
  ~label_set, ~year, ~month,
  "ind02", 2005, 6,
  "ind07", 2010, 6,
  "ind12", 2016, 6,
  "ind17", 2022, 6,
  "ind22", 2025, 6
)
occupation_eras <- tibble::tribble(
  ~label_set, ~year, ~month,
  "occ00", 2005, 6,
  "occ10", 2015, 6,
  "occ18", 2022, 6
)

# codes with no industry or occupation (armed forces, not applicable, unused)
no_group_fun <- function(label) grepl("armed forces|^N/A|not used", label, ignore.case = TRUE)

test_that("every industry code of a 2003+ list maps to a major industry", {
  purrr::pwalk(industry_eras, function(label_set, year, month) {
    codes <- value_labels[value_labels$variable == label_set, ]
    mind16 <- recode_mind16(codes$value, rep(year, nrow(codes)))
    unmapped <- codes[is.na(mind16) & !no_group_fun(codes$label), ]
    expect_equal(nrow(unmapped), 0, info = paste(label_set, unmapped$value, unmapped$label))
  })
})

test_that("every occupation code of a 2003+ list maps to a major occupation", {
  crosswalk <- read_mocc10_crosswalk(file.path(pilot_dir, "crosswalks", "mocc10.csv"))
  # Census lists judges (2110) apart from lawyers, but the CPS codes both as
  # 2100: 2110 never occurs in 2003-2026, and the crosswalk leaves it out
  never_used <- tibble::tibble(label_set = c("occ10", "occ18"), value = 2110)
  purrr::pwalk(occupation_eras, function(label_set, year, month) {
    codes <- value_labels[value_labels$variable == label_set, ]
    n <- nrow(codes)
    mocc10 <- recode_mocc10(codes$value, rep(year, n), rep(month, n), crosswalk)
    unmapped <- codes[is.na(mocc10) & !no_group_fun(codes$label), ]
    unmapped <- unmapped[!unmapped$value %in% never_used$value[never_used$label_set == label_set], ]
    expect_equal(nrow(unmapped), 0, info = paste(label_set, unmapped$value, unmapped$label))
  })
})
