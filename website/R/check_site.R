# Check the rendered site (_site/) before deploying; run from website/:
#   Rscript R/check_site.R
# Stops with a list of problems if any MkDocs-era address no longer resolves,
# or any internal link or image in a page points at a missing file.
site_dir <- "_site"

# a site path resolves if the file exists, or for a directory, its index.html
resolves_fun <- function(path) {
  path <- sub("[?#].*$", "", path)
  if (path == "" || endsWith(path, "/")) path <- paste0(path, "index.html")
  file.exists(path) || file.exists(file.path(path, "index.html"))
}

# 1. every page of the MkDocs site still has an address (legacy_urls.csv:
#    the live site's sitemap.xml, 2026-11-20)
legacy <- read.csv("legacy_urls.csv")$path
legacy_broken <- legacy[!vapply(file.path(site_dir, sub("^/", "", legacy)), resolves_fun, logical(1))]

# 2. relative href/src links in every page point at existing files
pages <- list.files(site_dir, pattern = "\\.html$", recursive = TRUE, full.names = TRUE)
links <- do.call(rbind, lapply(pages, function(page) {
  html <- paste(readLines(page, warn = FALSE), collapse = "\n")
  refs <- regmatches(html, gregexpr('(href|src)="[^"]*"', html))[[1]]
  refs <- sub('^(href|src)="', "", sub('"$', "", refs))
  # skip external, in-page, data and script links
  refs <- refs[!grepl("^(https?:|mailto:|tel:|#|data:|javascript:|//)", refs) & refs != ""]
  if (length(refs) == 0) return(NULL)
  data.frame(page = page, link = refs)
}))
links$ok <- mapply(function(page, link) resolves_fun(file.path(dirname(page), link)), links$page, links$link)
links_broken <- unique(links[!links$ok, c("page", "link")])

cat(length(legacy), "MkDocs-era addresses checked,", length(legacy_broken), "broken\n")
cat(nrow(links), "internal links checked in", length(pages), "pages,", nrow(links_broken), "broken\n")
if (length(legacy_broken) > 0 || nrow(links_broken) > 0) {
  if (length(legacy_broken) > 0) cat("\nMkDocs-era addresses that no longer resolve:\n", paste0("  ", legacy_broken, "\n"))
  if (nrow(links_broken) > 0) cat("\nBroken links:\n", paste0("  ", links_broken$page, " -> ", links_broken$link, "\n"))
  quit(status = 1)
}
