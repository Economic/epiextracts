# Build the Quarto site. Run from website/: Rscript build.R
# (figure data is built separately and less often: Rscript R/figure_data.R)
# Rendering runs the pre-render scripts in _quarto.yml first: the version
# values and the variable pages (R/build_variable_pages.R) are regenerated.

# render the whole site into _site/
quarto::quarto_render(as_job = FALSE)
