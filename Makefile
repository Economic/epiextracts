# Monthly release (from the cutover, January 2027): the R pipeline's accepted
# files in r_pilot/output/ and the Quarto site. Run after tar_make() and
# r_pilot/scripts/accept_release.R (commit what it prints). Every data deploy
# runs checkrelease first. Rehearse with DRYRUN=1 (rsync and aws only list
# what they'd do; the zips are still built, in deploy_stage/).
all: deploydata deploywebdata deploywebcode deployquartodocs

# Stata fallback (until after the March 2027 release, February 2027 data):
# deploy Stata's files from extracts/ instead (after its create_extracts),
# ungated. The docs stay on the Quarto site; `make rollbackdocs` puts the
# MkDocs site back. See r_pilot/PIPELINE.md, "If the R release can't go out".
stata-fallback:
	$(MAKE) STATA_FALLBACK=1 createfeather deploydata deploywebdata deploywebcode

# where the deployed files come from, and the gate in front of each data deploy
DATA_DIR := $(if $(STATA_FALLBACK),extracts,r_pilot/output)
GATE := $(if $(STATA_FALLBACK),,checkrelease)
SAMPLES := basic org march may
# DRYRUN=1: rsync and aws list what they'd change, the cleanup what it'd remove
RSYNC_DRY := $(if $(DRYRUN),--dry-run)
AWS_DRY := $(if $(DRYRUN),--dryrun)
CLEANUP_DRY := $(if $(DRYRUN),--dry-run)

# last year of data (e.g. 2026 from latestdata: 2026m9), for the zip file names
DATA_END_YEAR := $(shell sed -n 's/^latestdata: *\([0-9]\{4\}\).*/\1/p' config/release.yml)

.PHONY: all stata-fallback checkrelease deploydata createdocs deploywebdocs rollbackdocs docs checkdocs deployquartodocs deploywebcode deploywebdata deployado createextracts parity createfeather

# Stata fallback only: .feather copies of Stata's .dta files in extracts/
createfeather:
	Rscript extracts_to_feather.R

# R pipeline (r_pilot/): builds every sample's extracts as .dta and .feather
# in r_pilot/output/, and the website's data. Hours when code changes: for a
# full build run it in the background (CLAUDE.md) rather than through make.
createextracts:
	cd r_pilot && Rscript -e 'targets::tar_make()'

# Compare the 12 newest months with Stata's published files, after
# createextracts (r_pilot/scripts/check_parity.R): Basic/ORG's months in the
# window and the latest March file if its March falls in it. Fails
# on any difference outside the parity exception lists; warns if Stata's code
# changed since the last accepted release. A few minutes. Retired at the
# cutover: the published files are then the R ones, so there is nothing to
# compare with (remove this target then).
parity:
	cd r_pilot && Rscript scripts/check_parity.R

# Deploy gate (r_pilot/scripts/check_release.R): passes only for files of the
# release accepted with r_pilot/scripts/accept_release.R and committed, each
# unchanged since. RELEASE_FILES (relative to r_pilot/) are the files about to
# be deployed. To deploy anyway: make <target> FORCE="reason"; the reason is
# recorded in r_pilot/checks/change_history.csv. Runs once per make call,
# before deploydata and deploywebdata.
RELEASE_FILES ?= output/epi_cps*
checkrelease:
	cd r_pilot && Rscript scripts/check_release.R $(if $(FORCE),--force "$(FORCE)") $(RELEASE_FILES)

# Copy each sample's files to /data/cps/<sample>/epi/ (read-only), then remove
# the monthly files an annual file replaces (December data: the year is
# complete; r_pilot/scripts/remove_superseded_published.R).
deploydata: $(GATE)
	@set -e; for s in $(SAMPLES); do \
	  rsync -avh $(RSYNC_DRY) --chmod=0444 $(DATA_DIR)/epi_cps$${s}_* /data/cps/$$s/epi/; \
	  (cd r_pilot && Rscript scripts/remove_superseded_published.R $(CLEANUP_DRY) /data/cps/$$s/epi $(abspath $(DATA_DIR))/epi_cps$${s}_*); \
	done

createdocs:
	cd documentation && mkdocs build 

deploywebdocs:
	aws s3 sync $(AWS_DRY) documentation/site/ s3://microdata.epi.org/

# put the MkDocs site back (until after the March 2027 release): its pages
# overwrite the Quarto ones at the same addresses
rollbackdocs: createdocs deploywebdocs

# Quarto site (website/), built from the R pipeline's docs metadata and figure
# data (tar_make in r_pilot/ writes website/data/). The published site from
# the cutover (replaces createdocs/deploywebdocs). The render stops on any Quarto warning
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
	aws s3 sync $(AWS_DRY) website/_site/ s3://microdata.epi.org/

deploywebcode:
	cp code/ado/keepifexist.ado packages/stata
	cp code/ado/keepifexist.sthlp packages/stata
	cp code/ado/load_epiextracts.ado packages/stata/
	cp code/ado/load_epiextracts.sthlp packages/stata/
	cp code/ado/load_epiextracts.pkg packages/stata/
	cp code/ado/stata.toc packages/stata/
	aws s3 sync $(AWS_DRY) packages/stata/ s3://microdata.epi.org/stata --exclude ".gitignore*" --delete

# Zips of the .dta files and tarballs of the .feather files, built in
# deploy_stage/ and synced to the bucket (--delete there removes only older
# zips and tarballs), then removed.
deploywebdata: $(GATE)
	mkdir -p deploy_stage
	rm -f deploy_stage/epi_cps*.zip deploy_stage/epi_cps*.tar.gz
	zip -j deploy_stage/epi_cpsbasic_1976_1999.zip $(DATA_DIR)/epi_cpsbasic_19*.dta
	zip -j deploy_stage/epi_cpsbasic_2000_$(DATA_END_YEAR).zip $(DATA_DIR)/epi_cpsbasic_20*.dta
	zip -j deploy_stage/epi_cpsmarch_1962_$(DATA_END_YEAR).zip $(DATA_DIR)/epi_cpsmarch_*.dta
	zip -j deploy_stage/epi_cpsmay_1973_1981.zip $(DATA_DIR)/epi_cpsmay_*.dta
	zip -j deploy_stage/epi_cpsorg_1979_$(DATA_END_YEAR).zip $(DATA_DIR)/epi_cpsorg_*.dta
	@set -e; for s in $(SAMPLES); do \
	  (cd $(DATA_DIR) && tar cf - epi_cps$${s}_*.feather) | pigz > deploy_stage/epi_cps$$s.tar.gz; \
	done
	cd deploy_stage && aws s3 sync $(AWS_DRY) . s3://microdata.epi.org/ --exclude "*" --include "epi_cps*.zip" --delete
	cd deploy_stage && aws s3 sync $(AWS_DRY) . s3://microdata.epi.org/ --exclude "*" --include "epi_cps*.tar.gz" --delete
	rm -f deploy_stage/epi_cps*.zip deploy_stage/epi_cps*.tar.gz

deployado:
	cp code/ado/load_rawcps.ado /usr/local/ado/
	cp code/ado/load_rawcps.sthlp /usr/local/ado/
	cp code/ado/load_epiextracts.ado /usr/local/ado/
	cp code/ado/load_epiextracts.sthlp /usr/local/ado/
	cp code/ado/merge_rawextracts.ado /usr/local/ado/
	cp code/ado/merge_rawextracts.sthlp /usr/local/ado/
	cp code/ado/keepifexist.ado /usr/local/ado/
	cp code/ado/keepifexist.sthlp /usr/local/ado/
