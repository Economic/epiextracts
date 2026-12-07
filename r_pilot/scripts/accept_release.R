# Accept a release (monthly runbook step 6), after a finished build has been
# reviewed. Run from r_pilot/:
#   Rscript scripts/accept_release.R
# Refuses if the last build had an error, anything is out of date, the build
# is for another version than config/release.yml, or the pipeline's code or
# settings have uncommitted changes. Lists the unexpected warnings and asks
# you to confirm. Then records checks/expected_changes.csv in
# checks/change_history.csv, makes this build's fingerprints the baseline,
# empties expected_changes.csv, writes checks/release_manifest.csv (the
# deploy gate checks files against it) and prints the commit to make.
# Reads the targets store and checks every target's state (a minute or so).
suppressMessages({
  source("packages.R")
  purrr::walk(list.files("R", pattern = "\\.R$", full.names = TRUE, recursive = TRUE), source)
})

config_version <- read_release_version("../config/release.yml")
message("Release ", config_version, ": checking the last build...")

# targets out of date, leaving out cpi, which reruns every build by design
Sys.setenv(EPI_CPI_CUE = "thorough")
outdated <- targets::tar_outdated()

# targets whose last run errored (failed checks included)
meta <- targets::tar_meta(fields = error)
errored <- meta$name[!is.na(meta$error)]

# the version the build stamped, and the one its fingerprints carry
built_version <- targets::tar_read(release_version)
fingerprints_file <- "reports/summary_fingerprints.csv"
fingerprint_version <- unique(readr::read_csv(fingerprints_file, col_select = "version", col_types = "c")$version)

# the pipeline's code and settings must be committed: the manifest records the commit
uncommitted <- git_uncommitted(c(".", "../config"))

problems <- release_build_problems(
  errored,
  outdated,
  built_version,
  config_version,
  fingerprint_version,
  uncommitted
)
if (nrow(problems) > 0) {
  message("Release ", config_version, " can't be accepted yet:")
  purrr::iwalk(split(problems$detail, problems$check), function(details, check) {
    message("  ", check, ":\n", paste0("    ", utils::head(details, 20), collapse = "\n"))
  })
  quit(status = 1)
}

# the warnings (review, don't block), and the changes about to be recorded
warnings <- unexpected_warnings(targets::tar_read(new_month), targets::tar_read(distribution_shifts))
expected <- readr::read_csv("checks/expected_changes.csv", col_types = "cciic", na = "")
message("\nThe build passed every check.")
if (nrow(warnings) > 0) {
  message("Unexpected warnings to have reviewed:")
  message(paste0("  ", warnings$report, ": ", warnings$text, collapse = "\n"))
} else {
  message("No unexpected warnings.")
}
message(
  "Expected changes to record in checks/change_history.csv: ",
  if (nrow(expected) == 0) "none" else paste0("\n", paste0("  ", expected$sample, " ", expected$variable, ": ", expected$reason, collapse = "\n"))
)
message("Until the cutover: has `make parity` passed for this build?")

# a person confirms
message("\nType yes to accept release ", config_version, ": ", appendLF = FALSE)
answer <- readLines(file("stdin"), n = 1)
if (!identical(tolower(trimws(answer)), "yes")) {
  message("Not accepted; nothing changed.")
  quit(status = 1)
}

output_dir <- read_output_dir("../config/pipeline.yml")
output_files <- list.files(output_dir, pattern = "^epi_cps.*\\.(dta|feather)$", full.names = TRUE)
message(
  "\nComputing a checksum of each of the ",
  length(output_files),
  " output files (several minutes; stopping now changes nothing)..."
)
result <- accept_release(problems, config_version, git_commit(), output_files)

# the commit to make (not made here: a person decides what goes into git)
message("\nAccepted. Commit with:\n")
message("  git add ", paste(file.path("r_pilot", result$files), collapse = " "))
message("  git commit -m \"Accept release ", config_version, "\"")
if (length(result$changelog) > 0) {
  message("\nDraft changelog lines for this release:\n", paste(result$changelog, collapse = "\n"))
}
