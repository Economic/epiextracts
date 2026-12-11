# How the R pipeline runs

This guide walks through the R pipeline that builds the EPI CPS extracts,
from the raw Census files to the release files and the website data. It is
written for two readers:

- someone who knows the Stata pipeline (`master.do`, `create_extracts.ado`,
  `generate_*.do`) and wants to find the same steps in R;
- someone new to the project who wants to follow one run from start to finish.

The README covers how to run it; this guide explains what happens when you do.

## Contents

1. [The pipeline in one picture](#1-the-pipeline-in-one-picture)
2. [Coming from Stata](#2-coming-from-stata)
3. [A few targets ideas](#3-a-few-targets-ideas)
4. [Before a run: settings](#4-before-a-run-settings)
5. [A run, step by step](#5-a-run-step-by-step)
6. [Following one variable](#6-following-one-variable)
7. [What reruns when you change something](#7-what-reruns-when-you-change-something)
8. [The monthly release](#8-the-monthly-release) ([year-end and January](#year-end-and-january), [Stata fallback](#if-the-r-release-cant-go-out-stata-fallback), [access](#access-you-need), [when Census changes industry or occupation codes](#when-census-changes-industry-or-occupation-codes))
9. [When something fails](#9-when-something-fails)
10. [Where things are](#10-where-things-are)

---

## 1. The pipeline in one picture

```
Settings: config/pipeline.yml, config/release.yml
  |
  v
1. Shared inputs ........ price index, wage limits, geography, occupation
  |                       crosswalk (used by steps 3 and 4)
  v
2. Raw files, read once . Census ASCII and Unicon .dta -> cache/raw/
  |
  v
3. Recode ............... every variable, year by year
  |
  v
4. Wage stage ........... hoursu1i -> weekpay -> wage -> wageotc
  |
  +---------------------------+
  |                           |
  v                           v
5. Unstamped files          6. Per-year summaries
   (.dta and .feather,        |
   in cache/files/)           +--> 7. Checks: validation gates and reports
  |                           |
  |                           +--> 10. Website data
  |                           |
  v                           |
8. Notes and release   <------+   (the notes use the summaries)
   files in output/,
   with the version
  |
  v
9. Release files read back and checked
```

Four samples go through these steps side by side:

| Sample | Years | Raw source | Wage stage? |
|---|---|---|---|
| Basic Monthly | 1976 to the latest month | Unicon .dta to 1993, Census ASCII from 1994 | yes |
| ORG | 1979 to the latest month | the Basic table, cut to the outgoing rotation groups (separate Unicon ORG files for 1979-1983) | yes |
| May | 1973-1981 | Unicon .dta | yes |
| March (ASEC) | 1962 to the latest March | Unicon .dta to 1997, Census ASCII from 1998 | no |

Basic and ORG share steps 2 and 3: each year is read and recoded once, and the
ORG extract is then cut from that table.

---

## 2. Coming from Stata

| In Stata | In R | Where |
|---|---|---|
| `master.do` globals (`$dataversion`, paths) | `config/release.yml` (version, latest month, latest March) and `config/pipeline.yml` (years, paths, workers) | `../config/` |
| `process_rawbasic`, `process_rawmarch` (ASCII to .dta) | parse each raw month into a parquet cache, once | `raw_parquet`, `march_raw`; `R/read/` |
| `create_extracts.ado` looping month by month with `$date`, `$monthlycps`, ... | one target per year; the year decides the source (Unicon or Census), which decides the recode functions | `basic_year`, `may_extract`, `march_extract`; `R/build/years.R` |
| `sample_cpsbasic.do`, `sample_cpsorg.do` | universe filters | `filter_basic_universe()`, `filter_org_universe()` in `R/build/years.R` |
| one `generate_<var>.do` per variable, with `if $date < tm(1994m1)` branches | one recode function per variable **per source**, listed in `variable_functions.csv`; a row in `variables.csv` | `R/recode/` |
| `adjust_wages.do`, `topcode_impute.ado` | the wage stage | `R/wages/` |
| `tc_fix.do` (2023-2024 top-code correction, run afterwards) | built into the top-coding step, so there is no separate fix | `add_weekpay()` in `R/wages/topcode.R` |
| `label define`, `label variable` | `value_labels.csv`, the `label` column of `variables.csv` | |
| `notes:` | generated notes (sources, availability) plus hand-written ones in `variable_caveats.csv` | `R/write/notes.R` |
| `saveold ..., version(13)` | a .dta writer that matches Stata's storage types | `R/write/dta.R` |
| `extracts_to_feather.R` | .feather written next to the .dta | `R/write/output.R` |
| `createdocs.do`, MkDocs | docs targets write data; the Quarto site in `../website/` renders it | `targets/docs.R`, `make docs` |
| manual spot checks, `test_variable.do` | validation gates on every run; unit tests in `tests/`; `scripts/preview_variable.R` for one variable on one year | `R/checks/`, `checks/` |

The biggest difference: Stata rebuilds whatever range you ask for, while
targets remembers what it built and reruns only what changed (section 3).

---

## 3. A few targets ideas

The pipeline uses the [targets](https://docs.ropensci.org/targets/) package.
Four ideas are enough to follow it:

- **A target is one named step and its saved result.** For example,
  `basic_extract` is "the Basic extract". The steps are defined in `targets/*.R`;
  the R functions they call live in `R/`.
- **A target can have branches, one per year.** `basic_extract` has one branch
  per year, so rebuilding 2026 doesn't touch 1995.
- **targets reruns only what is out of date.** A target reruns when its code,
  its inputs or a file it watches changes; everything downstream of it then
  reruns only if its result actually differs. Comments and blank lines in a
  function never cause a rerun.
- **Results are stored in `_targets/`.** Read any of them in R:

```r
# from r_pilot/
library(targets)
tar_read(release_version)                  # a small target
tar_read(basic_extract, branches = which(tar_read(years) == 2025))  # one year
tar_outdated()                             # what the next tar_make() will run
tar_visnetwork(targets_only = TRUE)        # the graph of targets
```

---

## 4. Before a run: settings

| File | What it sets | Edit when |
|---|---|---|
| `../config/release.yml` | `version`, `latestdata` (latest month), `latestmarch` | every release |
| `../config/pipeline.yml` | first years, skipped months (2025m10), reweight years (2000-2002), raw-data paths, `workers` and memory cap | rarely |
| `../config/cpi_projection.yml` | the CBO projection used for the current year's price index | each January, and when CBO updates it (section 8) |
| `variables.csv` | the variable list: stage, samples, export, label, Stata type | adding or changing a variable |
| `variable_functions.csv` | which recode function each variable uses for each source | adding or changing a variable |
| `value_labels.csv` | value labels | a label changes |
| `variable_caveats.csv` | hand-written notes for the .dta files | a note changes |

`_targets.R` reads these settings before anything runs. It also stops the run
if the packages that shape the output (arrow, dplyr, haven, readr, realtalk,
targets, assertr) don't match `renv.lock`.

**Memory.** Each worker can use about 10 GB. `workers` in `pipeline.yml` is set
to 1, and each worker is capped so a runaway one stops instead of crashing the
shared server. Check memory with `top` before raising it.

---

## 5. A run, step by step

Start a run from `r_pilot/` with `targets::tar_make()` (or `make
createextracts` from the repo root). Each step below names its targets file,
its main targets and the functions to read.

### Step 1: shared inputs — `targets/inputs.R`

- `release_version`: the version from `release.yml`.
- `cpi`, `wage_bounds`: the price index (from EPI's realtalk package, with
  the CBO projection for the current year) and each year's wage
  limits ($0.50 and $100 in 1989 dollars). Stata uses CPI-U-RS; R uses the
  chained CPI-U, extended with CPI-U-RS before 2000. `R/wages/cpi.R`.
- `state_geocodes`, `mocc10_crosswalk`: lookups from `suppdata/` and `crosswalks/`.
- `recode_context`, `extract_context`: the objects recode and wage functions can
  take as arguments (reweight years, lookups, wage limits).

### Step 2: raw files, read once — `targets/basic.R`, `may.R`, `march.R`

- `years`, `year_spec`: the years to build, and for each its months. The
  latest year is usually partial, so it also gets a "trailing window" of the
  previous year's months for the wage stage (as `create_extracts.ado` does).
- `raw_parquet`: every column of every month, parsed into `cache/raw/`. Census
  ASCII files are read with the NBER dictionaries in `code/dictionaries/`
  (`R/read/census_basic.R`); Unicon files are .dta (`R/read/unicon.R`). This is
  the slowest step (about 18 seconds a month), which is why it is cached: later
  steps read only the columns they need, so adding a variable never re-parses.
- `telework_parquet`: the telework supplement (2022m10-2024m5).
- `may_raw`, `march_raw`: the same for May and March (`R/read/cache.R`,
  `R/read/census_march.R`).

### Step 3: recode — `basic_year`, `may_extract`, `march_extract`

For each year (`recode_basic_year()` in `R/build/years.R`):

1. **Pick the source** from the year: `unicon_basic` before 1994,
   `census_basic` from 1994 (`data_source()` in `R/core/registry.R`). This
   replaces Stata's `if $date < tm(1994m1)` branches.
2. **Read only the raw columns** that source's recode functions need.
3. **Apply the universe** (`filter_basic_universe()`, as `sample_cpsbasic.do`).
4. **Compute every variable** (`run_stage()` in `R/core/registry.R`): for each
   variable in `variables.csv`, look up its function for this source in
   `variable_functions.csv` and call it. The order is worked out from the
   functions' arguments, so a variable is computed after the variables it reads.

May and March work the same way with their own sources (`unicon_may`;
`unicon_march` before 1998, `census_march` after).

### Step 4: wage stage — `basic_extract`, `org_extract`

`build_extract_year()` in `R/build/years.R` (as `adjust_wages.do`):

1. ORG only: cut the Basic table to the ORG universe (`filter_org_universe()`,
   as `sample_cpsorg.do`).
2. Add the trailing window for a partial year.
3. Run the four wage-stage variables in order (`R/wages/`):
   `hoursu1i` (imputed hours) → `weekpay` (top-coded, including the 2023-2024
   correction) → `wage` (trimmed to the wage limits) → `wageotc`.
4. Keep only the current year.

This runs separately on the Basic and the ORG table, as in Stata. May also runs
it inside `may_extract`; March has none.

### Step 5: unstamped files — `basic_dta`, `basic_feather`, `org_*`, `may_*`, `march_*`

`label_extract()` and `write_extract()` (`R/write/output.R`, `R/write/dta.R`)
add the variable and value labels and write one file per year (one per month
for a partial year) to `cache/files/`. These files carry a placeholder version,
so a new release doesn't rewrite unchanged years.

### Step 6: per-year summaries — `targets/summaries.R`

`year_summary_*` summarise each year once (`R/checks/summaries.R`): per variable
and month, rows, missing values, min, max and mean; per variable and year,
distinct values and their counts; duplicated identifiers; rule breaks; and the
monthly labor market statistics. The checks, notes and website read these
summaries, so nothing loads the extracts again.

### Step 7: checks — `targets/checks.R`

Gates fail the run (but let the rest finish); warnings and reports don't. See
the README's Outputs section for each gate's details.

| Target | Fails when | Settings |
|---|---|---|
| `validate_required` | a required variable is missing | `checks/required_variables.csv` |
| `validate_keys` | two rows of a month share identifiers | |
| `validate_labelled` | a labelled variable has an unlabelled value | `checks/unlabelled_values_allowed.csv` |
| `validate_ranges` | a value is outside its limits | `checks/value_ranges.csv` |
| `validate_area_codes` | an unknown metro area or county | `checks/area_codes*.csv` |
| `validate_rules` | a row breaks a rule across variables | `checks/value_rules*.csv` |
| `validate_regression` | an earlier year changed since the last release | `checks/summary_baseline.csv`, `checks/expected_changes.csv` |
| `warn_shifts` (warning) | a variable's values shifted sharply from the year before, and the shift isn't listed as explained | `checks/expected_shifts.csv` |
| `new_month_warning` (warning) | the latest month is far outside the previous 12 | `checks/new_month_bands.csv` |

Reports go to `reports/`: `unlabelled_values.csv`, `distribution_shifts.csv`,
`summary_fingerprints.csv`, `new_month.csv`, `constant_values.csv`.

### Step 8: notes and release files — `targets/release.R`

- `variable_notes` (`R/write/notes.R`): each variable's .dta notes, as Stata's
  `notes:` gave them: the raw columns each source reads (e.g. "1994-2012m4 CPS
  Basic: peage"), when the variable is available, and the caveats in
  `variable_caveats.csv`.
- `basic_release`, `org_release`, `may_release`, `march_release`
  (`R/write/stamp.R`): copy the unstamped files to `output/` with the release
  version in the data label, and write the notes into the .dta files. This takes
  minutes, so a new release restamps every year without rebuilding them.

### Step 9: release files checked — `validate_*_files`

`R/checks/release_files.R` reads each file in `output/` back (headers only) and
checks it holds what the pipeline meant to write: data label, columns in
order, labels, value labels, notes, rows and storage types.

### Step 10: website data — `targets/docs.R`

`docs_metadata`, `docs_figure_data` and `docs_wage_limits` write the data the
Quarto site in `../website/` uses. The site renders separately with `make docs`.

---

## 6. Following one variable

Take `age`:

1. **`variables.csv`** has its row: stage `basic`, exported in every sample,
   label "Age", Stata type `integer`.
2. **`variable_functions.csv`** names its function for each source. All five
   use `recode_age`. (A source with no row for a variable has no data for it:
   missing values.)
3. **The function** is in `R/recode/all_sources/common.R`:

   ```r
   recode_age <- function(raw_age) {
     age <- dplyr::if_else(raw_age < 0, NA_real_, raw_age) # missing if age < 0
     dplyr::if_else(age >= 80, 80, age) # top-code at 80 ("80+")
   }
   ```

   Its argument names are the columns it reads, here a raw column. An argument
   can also be another variable (e.g. `recode_basicwgt(cmpwgt, finalwgt, ...)`),
   which is how the computation order is set, or a context object
   (`reweight_years`, `wage_bounds`, ...).
4. **A `# Notes:` block** above a function holds what users should know about
   that source's version (the old Stata notes). `recode_notes.csv` lists them
   all by sample and era.
5. **Labels** come from `variables.csv` and `value_labels.csv`; the .dta notes
   from `variable_notes`.
6. **The website** page shows the recode functions and those of any
   intermediate variables they read.

Recode files are organized by source: `R/recode/census_basic/` (split by topic),
`unicon_basic.R`, `unicon_may.R`, `census_march.R`, `unicon_march.R`,
`march_both_eras.R`, and `all_sources/` for functions every source shares.

To add a variable, see "Adding a variable" in the README: `scripts/new_variable.R`
writes every file entry above, then you write the function, check it with
`scripts/check_registry.R` and `scripts/preview_variable.R`, and build.

---

## 7. What reruns when you change something

| You change | What reruns | Roughly |
|---|---|---|
| `release.yml` version only | notes, stamping, file checks | minutes |
| `release.yml` latest month | the current year (raw, recode, wages, files, summaries), stamping, checks | under an hour |
| a recode function's code | every year of the samples that use it, and everything after | hours |
| a comment or blank line | nothing | |
| a label in `variables.csv` or `value_labels.csv` | files, stamping (no recoding) | a few hours |
| `variable_caveats.csv` | notes, stamping, file checks | minutes |
| a wage function, or the price index | the wage stage onward (not recoding) | hours |
| `checks/*.csv` | that check only (`value_rules.csv`: every summary) | minutes |
| `R/read/` parsers | every raw file (avoid unless needed) | many hours |

Run `tar_outdated()` before `tar_make()` to see the actual list.

---

## 8. The monthly release

From the January 2027 release (December 2026 data), the R pipeline's files
and the Quarto site are the published ones. A release takes most of a day,
mostly waiting for the build. Census publishes a month's data about two
weeks after the month ends; EPI's release follows within a few days.

Work on the shared server in a terminal (or Positron) started in
`r_pilot/` for the R steps, and in the repository root for `make`.

1. **Settings.** In `../config/release.yml`: `version` (the release date,
   `YYYY.M.D`, e.g. `2027.1.14`), `latestdata` (the new month, e.g.
   `2026m12`), and `latestmarch` when a new March (ASEC) year is out
   (usually in September). In January, see
   [Year-end and January](#year-end-and-january) first.
2. **Raw data.** Download the month's public-use file from Census (e.g.
   `dec26pub.zip`, from the CPS Basic Monthly page) into
   `/data/cps/basic/census/raw/`. A new ASEC year goes into
   `/data/cps/march/census/raw/`. Leave the files zipped.
3. **Build.** Check that nothing else heavy is running
   (`ps -eo etime,cmd | grep tar_make`, `free -g`), then from `r_pilot/`:
   `nohup Rscript -e 'targets::tar_make()' > reports/tar_make.log 2>&1 &`.
   Follow it with `tail -f reports/tar_make.log`. A month with no code
   changes takes under an hour; a change to a recode function reruns every
   year that uses it (hours).
4. **Gates.** The log ends by listing any errored targets. Read each message
   with `targets::tar_meta(fields = error, complete_only = TRUE)`: it names
   the sample, variable and years. Fix the code, or, for an intended change,
   add a row with the reason to the gate's list in `checks/` (section 9),
   then run `tar_make()` again (only what changed reruns).
5. **Warnings** (review, don't block):
   - `reports/new_month.csv`: the new month's participation, employment,
     unemployment, median wage, union rate and each variable's missing share
     against the previous 12 months;
   - `reports/distribution_shifts.csv`: year-to-year shifts. Once a new
     large shift is explained, list it in `checks/expected_shifts.csv`.
6. **Changelog.** Add the release's entry at the top of "Recent changes" in
   `../documentation/docs/changes/changelog.md` (the Quarto site reads this
   file; it stays there until the Stata fallback ends): at least
   "#### Added" and the new month, plus anything that changed (step 7 prints
   draft lines for the accepted changes). Commit it with any settings.
7. **Accept the release:** `Rscript scripts/accept_release.R`. It refuses
   unless the last build finished with no errors, nothing is out of date,
   the version matches and the code is committed. It shows the unexpected
   warnings and asks you to type yes; then it records
   `checks/expected_changes.csv` in `checks/change_history.csv` (printing
   draft changelog lines), makes this build the regression baseline, empties
   the list and writes `checks/release_manifest.csv` (a checksum per file).
   Make the commit it prints.
8. **Rehearse the deploy:** `make DRYRUN=1 all` from the repository root.
   It checks the release (`make checkrelease`: the files must be those of
   the accepted, committed release, unchanged since), then lists what rsync
   and aws would copy or delete, and what monthly files the cleanup would
   remove (December data, see below). It also renders the website and
   checks its links, and builds the zips in `deploy_stage/`.
9. **Deploy:** `make all`. It copies the files to `/data/cps/<sample>/epi/`,
   uploads the zips, tarballs and Stata package to
   `s3://microdata.epi.org/`, and renders and uploads the website. To deploy
   files the gate refuses, give a reason: `make deploydata FORCE="reason"`;
   it's recorded in `checks/change_history.csv`.
10. **Finish:** push the commits to GitHub, and check the site
    (https://microdata.epi.org: the version on the home page, the changelog)
    and that `epiextractr::load_basic(<year>)` loads the new version.

### Year-end and January

- **December data (the January release)** completes the year: the build
  writes annual files (e.g. `epi_cpsbasic_2026.dta`) and deletes that year's
  monthly files from `cache/files/` and `output/`; `make deploydata` deletes
  them from `/data/cps/<sample>/epi/` too.
- **CBO projection.** The wage limits need a price index for every year
  with wages. Until the year's chained CPI-U is published, it is projected
  from CBO's forecast. Before the January data are built (the February
  release), add the new year's levels to `../config/cpi_projection.yml`
  (`cbo_c_cpi_u`, and `cbo_cpi_u` while the Stata fallback lasts) from CBO's
  latest 10-Year Economic Projections (annual sheet, calendar year). CBO
  usually publishes in January or February; until then use the previous
  file. Without the levels the build stops with a message naming the year.
- **Price index update.** The actual chained CPI-U comes from the realtalk
  package, pinned in `renv.lock`. Once realtalk has the previous year
  (after BLS's January CPI release; check `realtalk::c_cpi_u_extended_annual`),
  update it: `renv::update("realtalk")`, then `renv::snapshot()`, and commit
  `renv.lock`. The rebuild changes that year's wage limits (and any revised
  earlier years'), so `validate_regression` lists `wage`/`wageotc`: add
  those years to `checks/expected_changes.csv` with the reason ("actual
  C-CPI-U replaces the CBO projection") and note it in the changelog.
- **New record layout.** Census sometimes changes the Basic Monthly layout
  in January. If the month fails to parse, add the new dictionary and its
  row in `select_dictionary()` (`R/read/`).
- **Population controls.** January data usually carry new population
  controls, which shift weighted totals; `reports/new_month.csv` and
  `distribution_shifts.csv` will show it. Say so in the changelog.

### If the R release can't go out: Stata fallback

Until after the March 2027 release (February 2027 data), the Stata pipeline
can still publish a month. Use it only if the R build can't be fixed in
time, or published R files must be replaced at once; a short delay is
usually better. Stata's files lack the fixes listed in the 2027.1.14
changelog entry (`indcode` outside March, May employed-only earnings, the
March fixes, filled telework months), so those values change back for
users until the R files return.

1. **Stata code upkeep.** In `../code/ado/process_rawbasic.ado`, extend the
   end of the current dictionary's range (`cpsbjun2024`, line ~131) to the
   new month. For a month in 2027, `../code/ado/create_extracts.ado` needs a
   2027 price level: add `local cbo2027 = 340.3` (the `cbo_cpi_u` value in
   `cpi_projection.yml`) and a 2027 row computed like 2026's, as 2026's
   value times `cbo2027 / cbo2026`.
2. **Build.** In Stata (`stata-se`), from the repository root: `do master.do`
   (it reads the version and latest month from `config/release.yml`), then
   `process_rawbasic, begin(<month>) end(<month>)` and
   `create_extracts, begin(1962m1) end(<month>)` (all years, so every file
   carries the new version; several hours), then `do code/tc_fix.do`.
3. **Deploy:** `make stata-fallback` (try `make DRYRUN=1 stata-fallback`
   first). It makes the `.feather` copies and deploys `extracts/` without the
   release gate. The website stays the Quarto one; only if it must go back
   too, `make rollbackdocs` uploads the MkDocs site.
4. **Changelog:** say that the month was built with the previous pipeline
   and that the 2027.1.14 fixes return with the next release.

### Access you need

- **Server:** an account on the shared server, read access to `/data/cps/`.
- **Published folders:** write access to `/data/cps/<sample>/epi/`
  (`make deploydata`).
- **Website bucket:** AWS credentials that can write to
  `s3://microdata.epi.org/` (`aws s3 ls s3://microdata.epi.org/` works).
- **GitHub:** push access to `Economic/epiextracts`.
- **R:** the project's renv library (start R in `r_pilot/`; see section 9).

### When Census changes industry or occupation codes

About every five years Census switches to a new industry or occupation
code list (most recently industry 2022 codes, from 2025). The raw columns
(`indcode`, `occcode`) carry whatever list is current; the pipeline keeps
each list in its own variable (`ind70` ... `ind22`, `occ70` ... `occ18`)
for the months it was used, and maps every list into the consistent groups
`mind16` (major industry; `manuf` follows it) and `mocc10` (major
occupation). For a hypothetical industry list `ind27` used from 2027m1:

1. **The new variable.** A row in `variables.csv` after the last `ind*`
   (label "2027 Census Industry Classification", family `industry`, group
   `indocc`, blank Stata type as for the other lists), and a
   row in `variable_functions.csv` for every source naming the same
   function. In `R/recode/all_sources/industry_occupation.R`:
   `recode_ind27 <- function(indcode, year, month) in_window(indcode, year, month, from = c(2027, 1))`,
   and close the previous window: `recode_ind22`'s `in_window(...)` gets
   `to = c(2026, 12)`. Add `ind27` to March's order in `sample_columns.csv`,
   and (until the cutover) a "new column" row per sample in
   `parity_metadata_exceptions.csv`, as `scripts/new_variable.R` would.
2. **Value labels.** Census's code list goes into `value_labels.csv` as
   `ind27` rows (code and title).
3. **The major groups.** Map every new code: `recode_mind16()` (the 2003+
   branch, by 4-digit ranges; add a year branch if a code moves between
   groups) and `crosswalks/mocc10.csv` (rows for the new era from its first
   month, and close the previous era's `to`). Then add the list to
   `tests/testthat/test-classifications.R` (`industry_eras` or
   `occupation_eras`), which fails for any new code without a group.
4. **The raw layout.** Check whether the change came with a new record
   layout or renamed raw columns (as `ptio1ocd` did in 2021m3): if so, add
   the dictionary and its `select_dictionary()` row, or the new column to
   the recode function. The 2025 switch needed neither.
5. **Census's own recodes.** `dind03`/`mind03`/`docc03`/`mocc03` come from
   Census's detailed and major recode columns; check Census's notes for
   changed categories.
6. **Document it.** A `# Notes:` line on the new function, the
   availability, and a changelog entry.
7. **Check and build.** `Rscript scripts/check_registry.R`, `Rscript tests/testthat.R`,
   and `Rscript scripts/preview_variable.R ind27 basic 2027`, then
   `tar_make()`. Closing the old window edits a recode function, so every
   year is recoded (hours); years before the switch come out unchanged,
   which `validate_regression` confirms.

On the run, `validate_labelled` flags codes without a label,
`new_month_warning` a jump in `mind16`/`mocc10`'s missing share, and
`warn_shifts` the switch itself (add it to `checks/expected_shifts.csv`).

---

## 9. When something fails

- **A gate failed.** `tar_make()` lists it at the end; the error names the
  sample, variable and years. Read it again with
  `tar_meta(fields = error, complete_only = TRUE)`. Fix the code, or, if the
  change is intended, add a line to the gate's list in `checks/` with the reason.
- **`validate_regression` failed.** An earlier year changed. If you meant it
  (a fix), list it in `checks/expected_changes.csv`; if not, find the commit
  that changed it.
- **A worker ran out of memory.** The error mentions the memory cap. Keep
  `workers` at 1, or raise `worker_memory_gb` only after checking free memory.
- **The package check stopped the run** (e.g. "assertr: version 3.0.1,
  renv.lock has 3.1.0"). First make sure R was started in `r_pilot/`:
  `r_pilot/.Rprofile` activates the project library only then, so a session
  started elsewhere and moved with `setwd()` uses your personal library.
  Restart R there. If it still stops, the project library is behind
  `renv.lock` (e.g. after someone updated a package): run `renv::restore()`.
- **A target errored for one year.** Load its inputs and call the function
  yourself, e.g. `recode_basic_year(tar_read(raw_parquet, branches = i), ...)`;
  the target's command is in `targets/*.R`.

---

## 10. Where things are

```
r_pilot/
  _targets.R            setup: settings, registry, workers; combines targets/
  targets/              the steps: inputs, basic, may, march, summaries, checks, release, docs
  R/
    core/               settings, the variable registry and run_stage(), Stata helpers
    read/               raw file readers and the parquet cache
    recode/             recode functions, by source
    build/years.R       universes and each year's extract
    wages/              price index, hours imputation, top-coding, wage
    write/              labels, .dta writer, notes, stamping
    checks/             summaries, gates, regression and new-month checks
    docs/               website data
  variables.csv         the variable list
  variable_functions.csv  each variable's function per source
  value_labels.csv      value labels
  variable_caveats.csv  hand-written .dta notes
  recode_notes.csv      the Stata notes, matched to recode functions
  checks/               settings for the gates
  reports/              what each run reports
  tests/                unit tests (Rscript tests/testthat.R)
  cache/                raw parquet cache and unstamped files (not in git)
  output/               release files (not in git; `output_dir` in pipeline.yml)
  DEVIATIONS.md         deliberate differences from Stata
```
