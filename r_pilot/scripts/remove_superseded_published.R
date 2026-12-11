# Delete published monthly files that an annual file replaces (make
# deploydata, after copying the release files). Run from r_pilot/:
#   Rscript scripts/remove_superseded_published.R [--dry-run] <published dir> <release files>
# e.g. Rscript scripts/remove_superseded_published.R /data/cps/basic/epi output/epi_cpsbasic_*
# When December's data turn the partial year into a full year, the release
# holds its annual file and the published folder still holds last month's
# monthly files (epi_cps<sample>_<year>_<month>.<ext>); the deploy copies
# without deleting, so this removes them. Only those exact names, and only
# for years the release has as an annual file. --dry-run lists them only.
source("R/write/stamp.R")

# arguments: an optional --dry-run, the published folder, the release files
args <- commandArgs(trailingOnly = TRUE)
dry_run <- "--dry-run" %in% args
args <- setdiff(args, "--dry-run")
if (length(args) < 2 || !dir.exists(args[1])) {
  message("usage: Rscript scripts/remove_superseded_published.R [--dry-run] <published dir> <release files>")
  quit(status = 1)
}

# the release's files as they're named in the published folder
published <- file.path(args[1], basename(args[-1]))
removed <- remove_superseded_monthly_files(published, dry_run = dry_run)
if (length(removed) == 0) message("No superseded monthly files in ", args[1])
