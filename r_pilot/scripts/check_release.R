# Deploy gate (make checkrelease, run before each deploy target). Run from
# r_pilot/ with the files about to be deployed:
#   Rscript scripts/check_release.R output/epi_cpsbasic_* output/epi_cpsorg_*
# Passes only if config/release.yml's version was accepted
# (scripts/accept_release.R), checks/release_manifest.csv is committed, and
# every file matches its checksum there. To deploy anyway, give a reason:
#   Rscript scripts/check_release.R --force "reason" <files>
# (make ... FORCE="reason"); the override is recorded in
# checks/change_history.csv. Exits with status 1 when the deploy should stop.
suppressMessages({
  source("packages.R")
  purrr::walk(list.files("R", pattern = "\\.R$", full.names = TRUE, recursive = TRUE), source)
})

# arguments: the files, and an optional --force "reason"
args <- commandArgs(trailingOnly = TRUE)
force_at <- which(args == "--force")
reason <- if (length(force_at) == 1) args[force_at + 1] else NA_character_
files <- if (length(force_at) == 1) args[-c(force_at, force_at + 1)] else args
if (length(force_at) == 1 && (is.na(reason) || trimws(reason) == "")) {
  message("--force needs a reason, e.g. FORCE=\"hotfix for ... (approved by ...)\"")
  quit(status = 1)
}
if (length(files) == 0) {
  message("usage: Rscript scripts/check_release.R [--force \"reason\"] <files to deploy>")
  quit(status = 1)
}

config_version <- read_release_version("../config/release.yml")
manifest_file <- "checks/release_manifest.csv"
manifest <- if (file.exists(manifest_file)) {
  readr::read_csv(manifest_file, col_types = "ccccdc", na = "")
}

# committed: tracked by git and no changes since
tracked <- length(suppressWarnings(system2("git", c("ls-files", manifest_file), stdout = TRUE))) > 0
committed <- tracked && length(git_uncommitted(manifest_file)) == 0

problems <- deploy_problems(manifest, files, config_version, committed)
if (nrow(problems) == 0) {
  message("Release gate: ", length(files), " files of accepted release ", config_version, ", OK to deploy")
  quit(status = 0)
}

message("Release gate: don't deploy release ", config_version, ":")
purrr::iwalk(split(problems$detail, problems$check), function(details, check) {
  message("  ", check, ":\n", paste0("    ", utils::head(details, 20), collapse = "\n"))
})
if (is.na(reason)) {
  message("\nFix the above (usually: finish the build, run scripts/accept_release.R, commit),")
  message("or deploy anyway with a reason: make <target> FORCE=\"reason\"")
  quit(status = 1)
}

# override: record the reason next to the accepted changes, then let it through
append_change_history(
  "checks/change_history.csv",
  tibble::tibble(
    sample = NA_character_,
    variable = NA_character_,
    from_year = NA_integer_,
    to_year = NA_integer_,
    reason = paste0(reason, " [gate: ", paste(unique(problems$check), collapse = "; "), "]")
  ),
  config_version,
  "deploy override"
)
message("\nOverride recorded in checks/change_history.csv (commit it); deploying anyway.")
