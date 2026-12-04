# Quarto post-render step: a redirect page at each page's MkDocs-style address.
# The MkDocs site served /variables/income/wage/ (directory URLs); Quarto
# writes /variables/income/wage.html. For every page, write
# variables/income/wage/index.html forwarding to ../wage.html (anchors kept),
# so links to the old addresses keep working on the same S3 bucket.
site_dir <- "_site"

# every rendered page except the home and section index pages, and except
# redirect pages written by an earlier render
pages <- list.files(site_dir, pattern = "\\.html$", recursive = TRUE)
pages <- pages[basename(pages) != "index.html"]

redirect_html_fun <- function(target) {
  sprintf(paste0(
    '<!DOCTYPE html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<title>Redirecting</title>\n',
    '<link rel="canonical" href="%1$s">\n<meta name="robots" content="noindex">\n',
    '<meta http-equiv="refresh" content="0; url=%1$s">\n',
    # keep the #anchor of the old link
    '<script>location.replace("%1$s" + location.hash)</script>\n',
    '</head>\n<body><p>This page has moved to <a href="%1$s">%1$s</a>.</p></body>\n</html>\n'
  ), target)
}

for (page in pages) {
  # variables/income/wage.html -> variables/income/wage/index.html -> ../wage.html
  stub_dir <- file.path(site_dir, sub("\\.html$", "", page))
  dir.create(stub_dir, recursive = TRUE, showWarnings = FALSE)
  writeLines(redirect_html_fun(paste0("../", basename(page))), file.path(stub_dir, "index.html"), sep = "")
}

# variables now in another category than on the MkDocs site (e.g. hicov moved
# from income to health): also redirect the old category's address,
# variables/income/hicov/index.html -> ../../health/hicov.html
mkdocs_groups <- read.csv("../code/docs/variables_groups.csv")
variable_pages <- pages[startsWith(pages, "variables/")]
current <- data.frame(
  varname = sub("\\.html$", "", basename(variable_pages)),
  group = basename(dirname(variable_pages))
)
moved <- merge(mkdocs_groups[c("varname", "group")], current, by = "varname", suffixes = c("_old", "_new"))
moved <- moved[moved$group_old != moved$group_new, ]
for (i in seq_len(nrow(moved))) {
  stub_dir <- file.path(site_dir, "variables", moved$group_old[i], moved$varname[i])
  dir.create(stub_dir, recursive = TRUE, showWarnings = FALSE)
  target <- paste0("../../", moved$group_new[i], "/", moved$varname[i], ".html")
  writeLines(redirect_html_fun(target), file.path(stub_dir, "index.html"), sep = "")
}
