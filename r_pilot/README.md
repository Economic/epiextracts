# EPI CPS extracts in R (targets pipeline)

Builds the EPI CPS extracts from raw Census and Unicon files without Stata:
Basic Monthly from 1976, ORG from 1979, May 1973-1981 and March (ASEC) from
1962, through the latest month and March in `config/release.yml`. Basic, ORG
and May have 141 columns each and March 166 (200 variables in all,
`variables.csv`). Unicon .dta files cover Basic and ORG 1976-1993 (with
separate ORG files for 1979-1983), May, and March to 1997; raw Census files
cover Basic and ORG from 1994 and March from 1998. The latest year, if
incomplete, is written as monthly files, as Stata does. A separate check
compares every output column with the published Stata extracts until the
cutover (see "Parity check" below).
The migration plan and phases are tracked outside the repo; deliberate
differences from Stata are in [DEVIATIONS.md](DEVIATIONS.md).

New to the pipeline, or coming from the Stata version? Start with
[PIPELINE.md](PIPELINE.md), a step-by-step guide to how a run works.

## Running

```r
# from r_pilot/
targets::tar_make()
```

The first run parses every raw month (about 18 seconds each) into
`cache/raw/`. Later runs only redo what changed. Run the tests with:

```sh
Rscript tests/testthat.R
```

After editing `variables.csv`, `variable_functions.csv`,
`sample_columns.csv` or a recode function, check the registry first (about
15 seconds; lists each problem and exits with status 1):

```sh
Rscript scripts/check_registry.R
```

It checks that every named function exists, that every raw column a function
reads is in the cached files of a source that runs it, that
`sample_columns.csv` lists exactly the March variables, and that every
exported variable has a website short description. The tests run it too.

`renv` pins package versions (`renv.lock`); run `renv::restore()` on a new
machine. renv is activated by `r_pilot/.Rprofile` when R starts in `r_pilot/`;
a session started elsewhere and then `setwd()` here uses another library,
and `_targets.R`'s package check stops the run: restart R in `r_pilot/`.

### Parity check (until cutover)

The comparison with Stata's published files is a plain script, run after
the main pipeline once per release until cutover:

```sh
# from r_pilot/ (or `make parity` from the repo root)
Rscript scripts/check_parity.R
# also compare other sample-years, e.g. after a Stata change
Rscript scripts/check_parity.R basic 1994:1995 march 2010
```

It compares only the 12 newest months: Basic and ORG's months in the window
(e.g. 2025m12-2026m11, read month by month so a whole year never sits in
memory), and the latest March file if its March falls in the window. Earlier
months were verified in full; intended changes to them
(`checks/expected_changes.csv`) are checked by the regression check, not
against Stata (decided 2026-12-10: not worth the time and memory). For each file it compares the values column by column (with the
registry's tolerances, `parity_exceptions.csv`, and the wage limits both
pipelines share) and the labels, column order and data label (with
`parity_metadata_exceptions.csv`), reading the unstamped R files in
`cache/files/` and the published `.dta` files. It writes
`reports/parity_values.csv` and `reports/parity_metadata.csv` and exits with
status 1 on any difference. A few minutes, about 2 GB of memory.

If Stata's code (`code/variables/`, `code/ado/`, in this checkout or on
`master`) changed since the last accepted release
(`checks/release_manifest.csv`), it warns: a Stata change could reach the
earlier years it doesn't compare, so check those with the year arguments.

## How it fits together

| File | Role |
|---|---|
| `../config/pipeline.yml` | Years, skipped months, reweight years, paths, worker count |
| `../config/release.yml` | Release version (written into each extract's data label) |
| `../config/cpi_projection.yml` | CBO levels used to project the price index past the last actual year |
| `_targets.yaml` | The targets project (`main`: `_targets.R`) |
| `_targets.R` | Setup for the main pipeline (packages, settings, registry slices, workers); combines the files in `targets/` |
| `targets/` | The main pipeline's targets, one file per part: `inputs.R` (release, price index, wage limits, lookups), `basic.R` (Basic and ORG), `may.R`, `march.R`, `summaries.R`, `checks.R` (validation gates), `release.R` (notes, stamped files), `docs.R`. Each file's header lists the targets it reads from other files |
| `scripts/check_parity.R` | The parity check: this release's files against Stata's published ones (until cutover) |
| `variables.csv` | The variable registry: one row per variable (see below) |
| `variable_functions.csv` | Each variable's recode function per data source (`census_basic`, `unicon_basic`, `unicon_may`, `unicon_march`, `census_march`); a source without a row has no data for the variable |
| `sample_columns.csv` | Column order for samples whose published order differs from the registry's (March) |
| `value_labels.csv` | Value labels for exported variables |
| `variable_caveats.csv` | Hand-written variable notes the pipeline can't generate (top codes, universes, definition breaks); a blank `samples` means every sample. Source and availability notes are generated (R/write/notes.R) |
| `recode_notes.csv` | The Stata variable notes by sample and era, matched to the recode functions; `removed == FALSE` notes are the `# Notes:` comments above those functions (the rest are already on the website) |
| `air.toml` | Code formatting settings (see Code style below) |
| `crosswalks/mocc10.csv` | `mocc10` occupation code ranges by era (from `scripts/convert_mocc10.R`) |
| `parity_exceptions.csv` | Known, documented differences the parity check reports but allows |
| `parity_metadata_exceptions.csv` | Intended metadata changes (corrected value labels) the parity check allows |
| `checks/` | The validation gates' lists (blank sample = every sample): |
| `checks/required_variables.csv` | Variables that must never be missing, per sample, from a first year through an optional last year (`validate_required`); `max_missing` allows a few missing people per month (blank = none); a variable can have several rows (e.g. Basic `famwgt` 1989-1993, where Armed Forces records have none) |
| `checks/unlabelled_values_allowed.csv` | Values allowed without a value label, and variables that label only a top code (`validate_labelled`) |
| `checks/value_ranges.csv` | Each variable's limits (numbers, or the year's wage limits) and whether its values are whole (`validate_ranges`) |
| `checks/area_codes.csv` | Census's metro area, NECTA and state + county codes (generated by `scripts/build_area_codes.R`; `validate_area_codes`) |
| `checks/area_codes_extra.csv` | Codes the CPS used from older definitions, by hand, with the reason |
| `checks/value_rules.csv` | Rules across variables as R expressions, counted per month in the summaries (`validate_rules`; editing it reruns every summary) |
| `checks/value_rules_allowed.csv` | Months where a rule may break, with the reason |
| `checks/summary_baseline.csv` | The previous release's per-year summary fingerprints, which every year but the current one must match (`validate_regression`); replaced by `reports/summary_fingerprints.csv` when a release is accepted (`scripts/accept_release.R`) |
| `checks/expected_shifts.csv` | Year-to-year shifts already explained, so `warn_shifts` skips them (sample, variable, years, reason; blank sample or years = all); kept across releases |
| `checks/expected_changes.csv` | Changes to earlier years the regression check allows (sample, variable, years, reason; `*` = every variable); emptied when the baseline is replaced |
| `checks/change_history.csv` | Every accepted change (each release's `expected_changes.csv` rows, with version and date) and every deploy override with its reason; written by `scripts/accept_release.R` and `scripts/check_release.R`, never emptied; the source for changelog lines |
| `checks/release_manifest.csv` | The accepted release: version, commit, date and a checksum of every output file; the deploy gate (`make checkrelease`) checks files against it |
| `checks/new_month_bands.csv` | How far the latest month's statistics may move outside the previous 12 months' range before a warning (`new_month_warning`) |
| `R/core/` | Settings (`config.R`), the registry (`registry.R`: reads it, computes variables in dependency order, per-sample function sets and registry slices for targets), the registry pre-check (`precheck.R`, run by `scripts/check_registry.R`), the new-variable scaffold (`scaffold.R`, run by `scripts/new_variable.R`) and Stata semantics in R (`helpers.R`: rounding, `replace ... if`, missing as +∞) |
| `R/read/` | Reading each source's raw files into the parquet cache: `census_basic.R` (Census ASCII with the NBER dictionaries, telework supplement), `census_march.R` (Census ASEC files from 1998), `unicon.R` (Unicon Basic, ORG, May and March .dta files), `cache.R` (March inputs for either era; `read_raw_year()` reads cached months back) |
| `R/recode/` | Recode functions by data source, as in `variable_functions.csv`: `census_basic/` (by topic: `ids_weights.R`, `demographics.R`, `labor.R`, `earnings.R`, `industry.R`, `geography.R`), `unicon_basic.R`, `unicon_may.R`, `census_march.R`, `unicon_march.R`, `march_both_eras.R` (what both March eras call), and `all_sources/` (recodes every source uses alike, and the industry and occupation classifications) |
| `R/build/years.R` | Universe filters; builds each sample's extract for a year |
| `R/wages/` | The `wages` stage, run on Basic and ORG: hours imputation (`hours_imputation.R`), top-coding, wage and wageotc; the price index (chained CPI-U from realtalk, CBO projection for the current year) and wage limits (`cpi.R`) |
| `R/write/` | Labelled extract writing (`output.R`; `dta.R`, Stata 13 format), variable notes (`notes.R`), and copying the unstamped files to `output/` with the release version (`stamp.R`) |
| `R/checks/` | Per-year summaries of each extract (`summaries.R`: missing counts, min/max/mean, distinct values, duplicated identifiers, weighted monthly labor market statistics), the validation gates on them and the startup package check (`validate.R`), the regression check (`regression.R`), the new-month check (`new_month.R`), the stamped-file check (`release_files.R`), the one-year variable preview (`preview.R`, run by `scripts/preview_variable.R`), the parity check (`parity.R`) and the release comparison with Stata's files (`release_compare.R`) |
| `R/release/` | Accepting a release and the deploy gate (`accept.R`): the build's status, the change history and changelog lines, the manifest of output files and the checks against it; run by `scripts/accept_release.R` and `scripts/check_release.R` |
| `R/docs/` | Docs metadata (`docs.R`) and figure data (`figures.R`) for the Quarto site |

## Adding a variable

Four steps: scaffold, write the function, preview, build.

1. **Scaffold** (from `r_pilot/`):

   ```sh
   Rscript scripts/new_variable.R schenrl --label "Enrolled in high school or college last week" \
     --group education --samples "basic;org;may;march" --after gradeatn \
     --raw peschenr --labels "0=Not enrolled;1=Enrolled"
   ```

   It adds the variable's row to `variables.csv` after `--after` (the row's
   position sets the column order), a `variable_functions.csv` row for each
   source with data (`--sources`; by default the Census source of each
   sample: `census_basic`, plus `census_march` when in March), its place in
   March's column order (`sample_columns.csv`), the value labels, "new
   column" parity exceptions (Stata's files don't have it), a stub recode
   function in each source's file under `R/recode/`, a skipped test in
   `tests/testthat/test-recodes.R` and the website's short description
   (`code/docs/descriptions/shortdesc/`). `--dry-run` lists the files without
   changing them; the script's header lists every option.
2. **Write the function** in each stub. Its arguments are the columns it
   reads: raw columns (Unicon ones prefixed `u_`, Census March `m_`) or
   other registry variables; context objects (`reweight_years`,
   `state_geocodes`, `wage_bounds`, `mocc10_crosswalk`) can also be
   arguments. A source without a `variable_functions.csv` row gives missing
   values; to add an era later, add its row and function. Write the short
   description and the test, and document it: a `# Notes:` block above each
   function for what a user needs to know about that source's version, and
   a row in `variable_caveats.csv` for a note that belongs in the `.dta`
   files.
3. **Check and preview** (seconds each):

   ```sh
   Rscript scripts/check_registry.R                 # stubs left, typos, missing rows
   Rscript scripts/preview_variable.R schenrl basic 2013
   Rscript scripts/preview_variable.R schenrl march 2013
   ```

   The preview computes the variable on one cached year (or months: `1-3`)
   and shows the missing share by month, the values with their labels, a
   crosstab with the raw columns it reads, and the year before.
   In the console (R started in `r_pilot/`), the same three steps are
   functions, after `targets::tar_load_globals()` loads the pipeline:

   ```r
   targets::tar_load_globals()
   new_variable("schenrl", label = "Enrolled in high school or college last week",
     group = "education", samples = "basic;org;may;march", after = "gradeatn",
     raw = "peschenr", labels = c("0" = "Not enrolled", "1" = "Enrolled"))
   # ...write the functions, then reload so the session sees them:
   targets::tar_load_globals()
   check_registry()
   preview_variable("schenrl", "basic", 2013, months = 1:3)
   ```

4. **Build:** `tar_make()`. Raw columns it needs are read from the cache
   automatically. The website picks the variable up from the docs metadata
   `tar_make()` writes; its page shows the functions named in
   `variable_functions.csv`. Until the cutover, also run the parity check
   (`make parity`).

## Code style

Code is formatted with [Air](https://posit-dev.github.io/air/) (`air.toml`):
run `air format .` from `r_pilot/`, or format on save in Positron / VS Code.
Use `# fmt: skip` to keep a hand-aligned table as it is. targets hashes each
function's code without comments or whitespace, so comments never rerun
anything, but a formatting change that alters the code (such as added braces)
reruns every target that uses the function. The two raw-file readers
(`R/read/census_basic.R`, `R/read/census_march.R`) are excluded for that
reason: reformatting them would re-parse every raw file. Use purrr
(`map()`, `~ .x` lambdas) rather than `lapply()`/`sapply()`.

## Outputs

- `cache/files/`: each year's files without the version ("unstamped"),
  rewritten only when that year's data change; the parity check reads these.
- `output/epi_cps{basic,org,may,march}_<year>.feather` and `.dta`: the same
  files stamped with the release version (`*_release` targets, R/write/stamp.R), so
  a new release restamps every file in minutes. Labelled extracts with
  the data label `EPI CPS Basic Monthly Extracts, Version <version>` (ORG:
  `EPI CPS ORG Extracts, ...`). The `.dta` files are Stata 13 format with
  Stata's storage types and each variable's notes (generated by R/write/notes.R
  and written when stamping: the caveats, an availability note, and the raw
  columns each source reads, e.g. "1994-2012m4 CPS Basic: peage"),
  including `_dta[note1]`, which `load_epiextracts` reads.
- `reports/parity_values.csv` (parity check): per year, sample and variable: rows compared,
  missingness and value mismatches, non-whole values in integer columns, and
  rows in documented exception windows (`n_excepted`, `n_excepted_mismatch`).
- `reports/parity_metadata.csv` (parity check): variable labels, value labels, column order
  and data label against each published year.
- `parity_summary` target (parity check): fails if either report has a mismatch
  outside `parity_exceptions.csv` (metadata: `parity_metadata_exceptions.csv`).
- `year_summary_*` targets: one summary per sample and year (R/checks/summaries.R),
  read by the docs metadata and the gates below, so neither loads the
  extracts again; combined into `month_summaries`, `variable_summaries`,
  `key_summaries`, `pair_summaries`, `rule_summaries` and
  `indicator_summaries`.
- Validation gates (R/checks/validate.R), each failing with the sample, variable and
  years that broke it; they use `error = "continue"`, so every gate reports
  and the rest of the build still finishes (`tar_make()` then lists the
  failed gates):
  - `validate_required`: a variable in `required_variables.csv` is absent or
    has a missing value in any month from its first year.
  - `validate_keys`: two rows of a month share their identifiers (the keys
    the parity check matches rows on).
  - `validate_labelled`: a labelled variable has a value without a label
    that `unlabelled_values_allowed.csv` doesn't list (a blank sample there
    means every sample; a blank value, a variable that labels only a top
    code, such as `age`).
  - `validate_ranges`: a value outside its limits, or with a fraction where
    whole numbers are expected (`checks/value_ranges.csv`).
  - `validate_area_codes`: a metro area code, or a state + county pair, not
    in Census's lists or the extras.
  - `validate_rules`: a row breaks a rule across variables (e.g. usual hours
    only for the employed) outside the allowed months.
  - `validate_regression`: a year before each sample's current one (Basic and
    ORG: the latest year of data; March: the latest March; May: none)
    summarises differently from the previous release
    (`checks/summary_baseline.csv`): rows, missing values, distinct values,
    min, max, mean, the monthly statistics or the rows per value. Changes
    listed in `checks/expected_changes.csv` pass, and so do new variables.
  - `validate_{basic,org,may,march}_files`: a stamped file in `output/`, read
    back (headers only), doesn't hold what the pipeline meant to write: the
    data label, the registry's columns in order, variable labels, value
    labels, the notes, and its unstamped file's rows and storage types.
- `reports/unlabelled_values.csv`: values without a value label, per sample,
  variable and year (for reviewing the allowed list).
- `reports/distribution_shifts.csv`: for each variable, how much its spread
  of values changed from the previous year with data (0-1), and whether
  `checks/expected_shifts.csv` lists the shift (`expected`). Unlisted shifts
  of 0.3 or more are warnings, not failures (`warn_shifts`): add a shift you
  have explained (a new code list, a redesign, a universe change) to the
  list with its reason.
- `reports/summary_fingerprints.csv`: this run's per-year summary
  fingerprints. `scripts/accept_release.R` makes it the baseline
  (`checks/summary_baseline.csv`) when the release is accepted, so the next
  release is checked against this one.
- `reports/new_month.csv`: the latest month's weighted participation rate,
  employment-population ratio and unemployment rate (Basic, 16+,
  `basicwgt`), median wage and union rate (ORG, `orgwgt`), and every
  variable's missing share, against the previous 12 months; outside its band
  (`checks/new_month_bands.csv`) is a warning, not a failure
  (`new_month_warning`), since the economy can move.
- Before anything runs, `_targets.R` checks that the packages that shape the
  output (realtalk, arrow, dplyr, haven, readr, targets, assertr) match
  `renv.lock`, and stops if not (`check_package_versions()`).
