all: createdocs deploywebdocs createfeather deploydata deploywebcode deploywebdata

# last year of data (e.g. 2026 from latestdata: 2026m9), for the zip file names
DATA_END_YEAR := $(shell sed -n 's/^latestdata: *\([0-9]\{4\}\).*/\1/p' config/release.yml)

.PHONY: all checkrelease deploydata createdocs deploywebdocs docs checkdocs deployquartodocs deploywebcode deploywebdata deploywindata deployado createextracts parity stagerextracts

createfeather:
	Rscript extracts_to_feather.R

# R pipeline (r_pilot/): builds the Basic/ORG extracts, 1994-present, as .dta
# and .feather in r_pilot/output/. Not part of `all` until the cutover
# (Phase 4.6): Stata's extracts are still the published ones.
createextracts:
	cd r_pilot && Rscript -e 'targets::tar_make()'

# Compare what this release adds with Stata's published files, after
# createextracts (r_pilot/scripts/check_parity.R): Basic/ORG's latest year,
# the latest March year and the years checks/expected_changes.csv lists. Fails
# on any difference outside the parity exception lists; warns if Stata's code
# changed since the last accepted release. A few minutes. Until the cutover.
parity:
	cd r_pilot && Rscript scripts/check_parity.R

# Deploy gate (r_pilot/scripts/check_release.R): passes only for files of the
# release accepted with r_pilot/scripts/accept_release.R and committed, each
# unchanged since. RELEASE_FILES (relative to r_pilot/) are the files about to
# be deployed. To deploy anyway: make <target> FORCE="reason"; the reason is
# recorded in r_pilot/checks/change_history.csv. Until the cutover it guards
# the R files (stagerextracts); at the cutover the deploy targets use it too.
RELEASE_FILES ?= output/epi_cps*
checkrelease:
	cd r_pilot && Rscript scripts/check_release.R $(if $(FORCE),--force "$(FORCE)") $(RELEASE_FILES)

# Replace Stata's Basic/ORG 1994-present files in extracts/ with the R ones,
# so deploydata and deploywebdata publish them. Run after createfeather (which
# would otherwise rebuild these .feather files from the .dta). Gated: only
# files of an accepted release (checkrelease).
stagerextracts: RELEASE_FILES = output/epi_cpsbasic_* output/epi_cpsorg_*
stagerextracts: checkrelease
	rsync -avh r_pilot/output/epi_cpsbasic_* r_pilot/output/epi_cpsorg_* extracts/

deploydata:
	rsync -avh --chmod=0444 extracts/epi_cpsbasic* /data/cps/basic/epi/
	rsync -avh --chmod=0444 extracts/epi_cpsmarch* /data/cps/march/epi/
	rsync -avh --chmod=0444 extracts/epi_cpsmay* /data/cps/may/epi/
	rsync -avh --chmod=0444 extracts/epi_cpsorg* /data/cps/org/epi/

createdocs:
	cd documentation && mkdocs build 

deploywebdocs:
	aws s3 sync documentation/site/ s3://microdata.epi.org/

# Quarto site (website/), built from the R pipeline's docs metadata and figure
# data (tar_make in r_pilot/ writes website/data/). Not part of `all` until the
# cutover (Phase 8), when it replaces createdocs/deploywebdocs: its code
# snippets describe the R pipeline. The render stops on any Quarto warning
# (unresolved links); checkdocs checks every internal link and that each
# MkDocs-era address still resolves through a redirect page.
docs:
	cd website && quarto render 2>&1 | tee render.log
	@! grep -q "WARN" website/render.log || (echo "Quarto render warnings: see website/render.log" && false)
	$(MAKE) checkdocs

checkdocs:
	cd website && Rscript R/check_site.R

# no --delete: the bucket also holds the data files and the Stata package
deployquartodocs: docs
	aws s3 sync website/_site/ s3://microdata.epi.org/

deploywebcode:
	cp code/ado/keepifexist.ado packages/stata
	cp code/ado/keepifexist.sthlp packages/stata
	cp code/ado/load_epiextracts.ado packages/stata/
	cp code/ado/load_epiextracts.sthlp packages/stata/
	cp code/ado/load_epiextracts.pkg packages/stata/
	cp code/ado/stata.toc packages/stata/
	aws s3 sync packages/stata/ s3://microdata.epi.org/stata --exclude ".gitignore*" --delete

deploywebdata:
	cd extracts && zip epi_cpsbasic_1976_1999.zip epi_cpsbasic_19*.dta
	cd extracts && zip epi_cpsbasic_2000_$(DATA_END_YEAR).zip epi_cpsbasic_20*.dta
	cd extracts && zip epi_cpsmarch_1962_$(DATA_END_YEAR).zip epi_cpsmarch_*.dta
	cd extracts && zip epi_cpsmay_1973_1981.zip epi_cpsmay_*.dta
	cd extracts && zip epi_cpsorg_1979_$(DATA_END_YEAR).zip epi_cpsorg_*.dta
	cd extracts && aws s3 sync . s3://microdata.epi.org/ --exclude "*" --include "epi_cps*.zip" --delete
	rm extracts/epi_cps*.zip

	cd extracts && tar cf - epi_cpsbasic_*.feather | pigz > epi_cpsbasic.tar.gz
	cd extracts && tar cf - epi_cpsmarch_*.feather | pigz > epi_cpsmarch.tar.gz
	cd extracts && tar cf - epi_cpsmay_*.feather | pigz > epi_cpsmay.tar.gz
	cd extracts && tar cf - epi_cpsorg_*.feather | pigz > epi_cpsorg.tar.gz
	cd extracts && aws s3 sync . s3://microdata.epi.org/ --exclude "*" --include "epi_cps*.tar.gz" --delete
	rm extracts/epi_cps*.tar.gz

deployado:
	cp code/ado/load_rawcps.ado /usr/local/ado/
	cp code/ado/load_rawcps.sthlp /usr/local/ado/
	cp code/ado/load_epiextracts.ado /usr/local/ado/
	cp code/ado/load_epiextracts.sthlp /usr/local/ado/
	cp code/ado/merge_rawextracts.ado /usr/local/ado/
	cp code/ado/merge_rawextracts.sthlp /usr/local/ado/
	cp code/ado/keepifexist.ado /usr/local/ado/
	cp code/ado/keepifexist.sthlp /usr/local/ado/
