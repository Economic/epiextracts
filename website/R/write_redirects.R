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
