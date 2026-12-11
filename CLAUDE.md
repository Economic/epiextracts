# EPI CPS Microdata Extracts — CLAUDE.md

## Project Overview

This project produces uniform, cleaned extracts of the Current Population Survey (CPS) for public release at https://microdata.epi.org. It covers four CPS samples:

| Sample | Years | Source |
|--------|-------|--------|
| **Basic Monthly** | 1976–present | Unicon (pre-1994), Census/BLS raw ASCII (1994+) |
| **May** | 1973–1981 | Unicon |
| **ORG** (Outgoing Rotation Group) | 1979–present | Unicon (pre-1994), Census (1994+) |
| **March (ASEC)** | 1962–present | Unicon (pre-1998), Census (1998+) |

Output files: `epi_cps{basic|march|may|org}_{year}.{dta|feather}` (the current, partial year as monthly files `..._{year}_{month}`).

**Two pipelines.** From the 2027.1.14 release (December 2026 data) the published extracts and website come from the **R pipeline** (`r_pilot/`, files in `r_pilot/output/`, Quarto site in `website/`). The **Stata pipeline** (`master.do`, `code/`, files in `extracts/`, MkDocs site in `documentation/`) is kept as a fallback until after the March 2027 release (February 2027 data); the Stata sections below describe it. The monthly runbook is [r_pilot/PIPELINE.md](r_pilot/PIPELINE.md) section 8.

---

## Tech Stack

- **Primary language:** R with `targets` (`r_pilot/`, packages pinned with renv). Stata (`.do`, `.ado`) for the fallback pipeline and the `load_epiextracts` package
- **Documentation:** Quarto (`website/`, built from metadata the R pipeline writes). The MkDocs site (`documentation/`) stays only for `make rollbackdocs` during the fallback; its changelog file (`documentation/docs/changes/changelog.md`) is still the one both sites read
- **Deployment:** AWS S3 via `aws s3 sync`, `rsync` for internal data dirs
- **Orchestration:** `targets::tar_make()` builds; `Makefile` deploys

---

## Directory Structure

```
master.do                    # Entry point — sets globals, loads programs, example calls
Makefile                     # Release pipeline (feather conversion, docs, deploy)
extracts_to_feather.R        # DTA → Feather converter (R, parallel)
suppdata/
  cpiurs_extended.csv        # CPI-U-RS values used for wage trimming and deflation
  state_geocodes.csv         # State FIPS, Census codes, divisions, regions
code/
  ado/                       # Stata programs loaded via adopath
    create_extracts.ado      # Main workhorse — month-by-month extract creation
    process_rawbasic.ado     # Converts Census/BLS Basic Monthly raw ASCII to Stata (1994+)
    process_rawmarch.ado     # Converts Census March/ASEC raw ASCII to Stata (1998+)
    load_epiextracts.ado     # Public user-facing utility to load extracts
    load_rawcps.ado          # Dev utility to load raw CPS data
    merge_rawextracts.ado    # Dev utility: merge raw + processed for testing
    topcode_impute.ado       # Pareto-based top-code adjustment for wages
    keepifexist.ado          # Safely keep only existing variables
    valuelabel2md.ado        # Converts value labels to markdown tables
  variables/
    generate_*.do            # One script per variable (139 total)
  dictionaries/              # NBER/Census format dicts for raw ASCII parsing (~100 files)
    reweights/               # Reweight dictionaries
  docs/
    variables_groups.csv     # Master variable list with groups/categories
    descriptions/
      shortdesc/*.md         # One-line variable descriptions
      longdesc/*.md          # Full variable documentation
      availability/*.md      # Year/sample availability per variable
    analysis/
      *_analysis.do          # Webdoc scripts generating analysis figures for docs
    createdocs.do            # Generates MkDocs markdown from Stata/CSV sources
documentation/
  mkdocs.yml                 # Site config (version, latestdata, theme)
  docs/                      # MkDocs source pages
    variables/               # Auto-generated variable doc pages (10 subdirs)
    changes/changelog.md     # Release changelog (versioned)
    methodology/             # Technical methodology docs
packages/stata/              # Stata package files for public distribution
```

---

## Global Variables Set by `master.do`

```stata
global dataversion   "2026.5.14"   /* YYYY.M.DD — embedded in dataset labels/notes */
global code          "code/"
global extracts      "extracts/"
global suppdata      "suppdata/"
global codevars      "code/variables/"
global codedocs      "code/docs/"
global dictionaries  "code/dictionaries/"
global reweights     "code/dictionaries/reweights/"
global docs          "documentation/docs/"

* Raw data paths (external — not in repo)
global censusbasicraw   "/data/cps/basic/census/raw/"
global censusbasicstata "/data/cps/basic/census/stata/"
global censusmarchraw   "/data/cps/march/census/raw/"
global censusmarchstata "/data/cps/march/census/stata/"
global uniconbasic      "/data/cps/basic/unicon/"
global uniconmay        "/data/cps/may/unicon/"
global uniconmarch      "/data/cps/march/unicon/"
global uniconorg        "/data/cps/org/unicon/"
```

---

## Stata pipeline (fallback until after the March 2027 release): creating extracts

For a fallback release follow [r_pilot/PIPELINE.md](r_pilot/PIPELINE.md) ("If the R release can't go out"): it adds the upkeep (dictionary range, 2027 price level) and `make stata-fallback`.

### 1. Convert raw ASCII to Stata (Census data)
```stata
do master.do
process_rawbasic, begin(2025m5) end(2026m4)   /* Basic Monthly/ORG, 1994+ */
process_rawmarch, begin(1998) end(2018)       /* March/ASEC, 1998+ */
```
Uses NBER dictionaries in `code/dictionaries/` (~107 files, including `reweights/`) to parse fixed-width ASCII files from Census.

### 2. Create EPI extracts (all samples, all years)
```stata
create_extracts, begin(1962m1) end(2026m4)
do ${code}tc_fix.do     /* retroactive top-code corrections for 2023-2024 */
```
`create_extracts.ado` loops year-by-year and month-by-month, setting context globals then running each `generate_*.do` variable script. Output: one `.dta` per year per sample in `extracts/`.

**Context globals set inside `create_extracts`:**
- `$monthlycps`, `$maycps`, `$marchcps` — which sample is active
- `$basicfile` — 1 if this month has a basic monthly file
- `$earnerinfo` — 1 if ORG/earnings data available
- `$date` — current month in Stata monthly date format

### 3. Generate documentation (MkDocs, only for `make rollbackdocs`)
```stata
do code/docs/createdocs.do
```
Uses `webdoc` to create MkDocs markdown from variable descriptions and analysis scripts.

For variables ported to R (see `r_pilot/`), the "## Code" section shows the R recode instead of the Stata `generate_<var>.do` — run `Rscript code/docs/generate_r_snippets.R` first (reads `code/docs/r_snippets_map.csv`, extracts the relevant function(s) from `r_pilot/R/*.R` into `code/docs/r_snippets/<var>_rcode.R`). `docwrite.do` falls back to the Stata snippet automatically for any variable without an `r_snippets/` file, so not-yet-ported variables are unaffected.

---

## Release: `make`

Run from the project root, after `tar_make()` and `r_pilot/scripts/accept_release.R`. `DRYRUN=1` rehearses any target (rsync/aws only list changes; the cleanup only lists files).

```makefile
all: deploydata deploywebdata deploywebcode deployquartodocs
```

| Target | Action |
|--------|--------|
| `checkrelease` | Runs before `deploydata`/`deploywebdata`: passes only for the accepted, committed release's files, unchanged since (`FORCE="reason"` overrides, recorded in `r_pilot/checks/change_history.csv`) |
| `deploydata` | `rsync` `.dta`/`.feather` from `r_pilot/output/` to `/data/cps/{sample}/epi/`, then deletes monthly files an annual file replaces (`r_pilot/scripts/remove_superseded_published.R`) |
| `deploywebdata` | Zips (`.dta`) and tar.gz (`.feather`) built in `deploy_stage/`, synced to S3 |
| `deploywebcode` | Copy `.ado` files to S3 (Stata package distribution) |
| `docs` / `deployquartodocs` | Render the Quarto site and check its links / upload it to S3 |
| `stata-fallback` | Fallback only: `createfeather`, then the data and code deploys from `extracts/`, ungated |
| `rollbackdocs` | Fallback only: `createdocs` (MkDocs build) and `deploywebdocs` |
| `parity` | Retired at the cutover (compared R with Stata's published files) |

---

## Variable System

### 141 variables across 10 categories

Each variable has its own `code/variables/generate_{varname}.do` script. The master list with group assignments is `code/docs/variables_groups.csv`.

| Category | Count | Key Variables |
|----------|-------|---------------|
| Demographics | ~20 | `age`, `female`, `hispanic`, `wbho`, `wbhao`, `wbhom`, `married`, `veteran`, `citizen`, disability flags (`diffhear`, `diffmemory`, etc.) |
| Employment | ~20 | `lfstat`, `emp`, `unemp`, `union`, `unmem`, `uncov`, `selfemp`, `cow1`, `cow2`, `pubsec`, `pubst`, `pubfed`, `publoc` |
| Income/Wages | ~12 | `wage`, `wageotc`, `weekpay`, `wage_noadj`, `earnhour`, `otcamt`, `faminc`, `a_weekpay`, `tc_weekpay` |
| Hours | ~10 | `hoursu1`, `hoursu2`, `hourslw1`, `hourslw2`, `hoursumay`, `hoursvary`, `hoursu1i` (imputed), `hourslwtw` (telework) |
| Education | 4 | `educ`, `gradecom`, `gradehi`, `gradeatn` |
| Geography | ~8 | `statefips`, `division`, `region`, `countyfips`, `cbsafips`, `cbsasize`, `metstat` |
| Industry | ~10 | `indcode`, `ind70/80/90/02/07/12/17/22`, `mind03`, `mind16`, `dind03` |
| Occupation | ~10 | `occcode`, `occ70/80/90/00/10/18`, `mocc03`, `mocc10`, `docc03` |
| Identifiers | ~15 | `hrhhid`, `hhid`, `famid`, `year`, `month`, `hhseq`, `pernum` |
| Weights | ~12 | `finalwgt`, `basicwgt`, `cmpwgt`, `orgwgt`, `hhwgt`, `famwgt`, `earnwgt` |

### Variable script conventions

Scripts check context globals to handle era-specific source variable names:
```stata
* typical pattern in a generate_*.do script
if $monthlycps {
    if $date < tm(1994m1) {
        * Unicon era variable names
        gen wage = prernwa ...
    }
    else {
        * Census era variable names
        gen wage = pternwa ...
    }
}
```

---

## Key Technical Details

### CPI adjustment
- Uses **CPI-U-RS** (extended) from `suppdata/cpiurs_extended.csv`
- Base year: **1989**
- Wage trimming bounds: `wage_lower = $0.50 × CPI_ratio`, `wage_upper = $100.00 × CPI_ratio`
- 2026 CPI: projected using CBO's 2025–2026 growth rate (applied in `create_extracts.ado`)

### Top-code handling
| Period | Method |
|--------|--------|
| Pre-April 2023 | Fixed ceiling ($2,884.61/week); Pareto imputation via `topcode_impute.ado` |
| April 2023–March 2024 | Dynamic Census top-codes (phased rollout by `minsamp`); `tc_fix.do` applies retroactive corrections |
| April 2024+ | No adjustment needed (dynamic codes fully standard) |

### Hours imputation (`hoursu1i`)
For non-hourly workers (`paidhre == 0`) who report "hours vary," hours are imputed via regression on demographics and industry. Used in wage calculation.

### Race/ethnicity coding evolution
- `wbho`: White, Black, Hispanic, Other (1989+)
- `wbhao`: adds Asian category (1989+)
- `wbhom`: multiracial-aware version (2003+)
- `wbo_only`, `wbho_only`: single-race only variants

### Industry/occupation over time
Census reclassifies codes periodically. Both raw Census codes (`ind02`, `ind07`, etc.) and harmonized codes (`mind16`, `mocc10`) are included. Harmonized codes require manual crosswalk maintenance.

---

## Stata Dependencies (must be installed)

```stata
ssc install webdoc, replace
ssc install gtools
ssc install ashell, replace
ssc install moreobs, replace
ssc install maptile, replace
ssc install spmap, replace
ssc install labutil, replace
maptile_install using "http://files.michaelstepner.com/geo_statehex.zip"
maptile_install using "http://files.michaelstepner.com/geo_cbsa2013.zip"
maptile_install using "http://files.michaelstepner.com/geo_state.zip"
maptile_install using "http://files.michaelstepner.com/geo_county2014.zip"
```

Also requires: Python `tabulate` module, EPI CPI Stata package (`github.com/Economic/cpi`).

---

## Versioning & Release Cadence

- **Version format:** `YYYY.M.DD` (e.g., `2026.5.14` = May 14, 2026)
- **Frequency:** Monthly, typically ~2 weeks after Census releases new CPS data
- **Version is set** in `config/release.yml` (`version`, `latestdata`, `latestmarch`), read by the R pipeline, the Quarto site, `master.do` and `documentation/mkdocs.yml`
- **Changelog:** `documentation/docs/changes/changelog.md` — must be updated with every release
- **Critical bugs** may trigger retroactive updates across prior releases (e.g., the 2023–2024 top-code fix)

### Steps to update for a new month
See the R monthly runbook below (full version: [r_pilot/PIPELINE.md](r_pilot/PIPELINE.md) section 8, including year-end/January and the Stata fallback).

---

## Development & Testing

- **Test template:** `code/test_variable.do` — loads a date range, merges raw+processed via `merge_rawextracts.ado`, runs crosstabs
- **No automated test suite** — testing is manual spot-checks and crosstab review
- **Log file:** `test_create_extracts.log` — generated during test runs
- **Dev workflow:** use `merge_rawextracts.ado` to load a processed extract and merge back specific raw Census variables for comparison

---

## R pipeline (`r_pilot/`)

An R/targets rebuild of the whole pipeline (Basic, ORG, May, March). **From the 2027.1.14 release (December 2026 data) it is the published pipeline**, with the Quarto site; Stata stays as a fallback until after the March 2027 release.

- **Docs:** [r_pilot/PIPELINE.md](r_pilot/PIPELINE.md) walks through a run step by step (start here); [r_pilot/README.md](r_pilot/README.md) is the reference (every file, check and report); [r_pilot/DEVIATIONS.md](r_pilot/DEVIATIONS.md) lists deliberate differences from Stata.
- **Settings:** `config/release.yml` (version, latest month, latest March; shared with Stata), `config/pipeline.yml` (years, paths, `workers: 1`, memory cap), `config/cpi_projection.yml`.
- **Variables:** `r_pilot/variables.csv` (registry), `variable_functions.csv` (recode function per source), `value_labels.csv`, `variable_caveats.csv`; recode functions in `r_pilot/R/recode/`. The website (Quarto, `website/`) reads the metadata the pipeline writes.

### Running it

- **Start R in `r_pilot/`.** `r_pilot/.Rprofile` activates renv only when R starts there; a session started at the repo root and then `setwd()` uses the personal library, and `_targets.R`'s package check stops it (e.g. "assertr: version 3.0.1, renv.lock has 3.1.0"). Don't `renv::restore()`/`snapshot()` for that: restart R in `r_pilot/`.
- **Full build, in the background:** `cd r_pilot && nohup Rscript -e 'targets::tar_make()' > reports/tar_make.log 2>&1 &`. A run with nothing new takes minutes; a change to a recode function reruns every year that uses it (hours). Watch with `tail -f reports/tar_make.log`; `+ x declared [N branches]` is printed for every per-year target each run and isn't a rebuild, only `dispatched`/`completed` lines are.
- **What will run:** `targets::tar_outdated()` overstates it: `cpi` reruns every time (package data targets can't watch), so everything downstream is listed even though it skips when the values are unchanged. `Sys.setenv(EPI_CPI_CUE = "thorough")` first gives the real list.
- **Part of the pipeline:** `targets::tar_make(names = ...)` builds the named targets and what they need, e.g. one sample's files: `tar_make(names = c(basic_dta, basic_feather))`.
- **Tests:** `Rscript tests/testthat.R` from `r_pilot/` (unit tests on small inputs, a few minutes).
- **Variables:** `Rscript scripts/new_variable.R` scaffolds a new one, `scripts/check_registry.R` checks the registry files (seconds), `scripts/preview_variable.R <var> <sample> <year>` runs one variable on one cached year (replaces `test_variable.do`). See the README's "Adding a variable".
- **Parity with Stata (retired at the cutover):** `make parity` (`r_pilot/scripts/check_parity.R`) compared the 12 newest months with Stata's published files; from the 2027.1.14 release the published files are the R ones, so there is nothing to compare. Remove it with the rest of the Stata code after the fallback ends.

### Monthly runbook

Full version, for people: [r_pilot/PIPELINE.md](r_pilot/PIPELINE.md) section 8.

1. **Settings:** `config/release.yml` (`version`, `latestdata`, `latestmarch` when a new March is out). The new raw month goes in `/data/cps/basic/census/raw/` (a new ASEC year in `/data/cps/march/census/raw/`).
2. **Build:** from `r_pilot/`, check nothing else heavy is running (`ps -eo etime,cmd | grep tar_make`, `free -g`), then run `tar_make()` in the background (above).
3. **Checks (fail the build, but every check still runs):** the log ends with any errored targets; read the messages with `targets::tar_meta(fields = error)` (filter to non-missing). Each names the sample, variable and years. Fix the code, or, for an intended change, add a row with the reason to the check's list in `r_pilot/checks/`. See PIPELINE.md section 9.
   - `validate_regression` (an earlier year changed since the last release): if intended, list it in `checks/expected_changes.csv` and rerun; if not, it's a bug: don't release, find the commit.
4. **Warnings (review, don't block):** `reports/new_month.csv` (the new month's participation, employment, unemployment, median wage, union rate and each variable's missing share against the previous 12 months) and `reports/distribution_shifts.csv` (year-to-year shifts; once a new large shift is explained, list it in `checks/expected_shifts.csv`).
5. **Changelog:** the release's entry at the top of `documentation/docs/changes/changelog.md` (read by the Quarto site; moves to `website/changes/` after the fallback ends). Commit it.
6. **Accept the release:** `Rscript scripts/accept_release.R` from `r_pilot/`. It refuses unless the last build finished with no errors, nothing is out of date, the version matches and the pipeline's code is committed; lists the unexpected warnings and asks you to type yes; then records `checks/expected_changes.csv` in `checks/change_history.csv` (permanent; it prints draft changelog lines), makes this build's fingerprints the baseline, empties the list and writes `checks/release_manifest.csv` (a checksum per output file). It prints the commit to make; make it.
7. **Deploy:** `make DRYRUN=1 all` to rehearse, then `make all` (see "Release: `make`"). Push the commits.
8. **Year-end and January** (PIPELINE.md): December data turn the year's monthly files into annual ones (the old monthly files are deleted when stamping and on deploy); before the January data, add the new year's CBO levels to `config/cpi_projection.yml` (`cbo_c_cpi_u`; `cbo_cpi_u` too while the fallback lasts, matching `create_extracts.ado`); when realtalk has the previous year's actual chained CPI-U, update it in renv (that year's wage limits change: expected change, changelog).

---

## Server memory: parallel jobs

The R pipeline in `r_pilot/` crashed the shared server (Oct 2026) by running 8 crew workers at once. Each worker holds a year of CPS data, so a worker can need about 10 GB. Precautions for any parallel run (targets/crew, future, mclapply):

- **Use fewer workers.** Use about 4 (`workers` in `config/pipeline.yml`, `future::plan(multisession, workers = 4)`, or `mc.cores = 4`). At roughly 10 GB per worker, 4 workers is already about 40 GB.
- **Load less into each worker.** Read only the columns and rows it needs, e.g. `arrow::open_dataset() |> select() |> filter() |> collect()` (`read_raw_year()` already selects columns). Don't send large objects from the main session to every worker.
- **Set a safety limit.** Call `unix::rlimit_as(12e9)` inside each worker. A worker that goes over about 12 GB then errors out instead of taking down the server.
- **Measured (Oct 2026, year 1996, the heaviest step is parity):** one worker peaks at about 9.2 GB resident and 14.2 GB virtual. The server is a VM with dynamic memory (22-30 GB seen), so `config/pipeline.yml` uses 1 worker. `rlimit_as` caps *virtual* memory, which arrow pushes to about 1.5x resident, so the cap there is 16 GB (`worker_memory_gb`, set as each crew worker starts via `r_arguments`). A 12 GB cap stops the parity step at about 8 GB resident.
- **Check before scaling up.** Run one worker first (e.g. one year's target) and watch its memory in `top`/`htop`. Multiply that by the number of workers before launching the full `tar_make()`.
- **Don't build the extracts yourself (Claude).** Never run `tar_make()` or any full extract build, in the background or otherwise. The same goes for running the parity check over many years (`scripts/check_parity.R` with a long year range); the default `make parity` (the release's few files) is fine. Finish all the work for a phase (code, registry, tests, docs), then ask the user to run `tar_make()` from `r_pilot/`. Small checks on one month or one year are fine.

## Common Gotchas

- **October 2025 is skipped** in `create_extracts.ado` (hardcoded `continue` for 2025m10) — likely a data quality issue with that month's release
- **Unicon vs Census era** variable names differ; all `generate_*.do` scripts must handle both
- **`keepifexist.ado`** is used throughout because not all variables exist in all samples/years — use it instead of `keep varlist` to avoid errors
- **`adopath ++ ${code}ado`** in `master.do` must run before any program is called; always run `master.do` first
- **CPI for the current year** is a CBO projection (`config/cpi_projection.yml`), not official data, until realtalk has the year's actual chained CPI-U (PIPELINE.md, "Year-end and January")
- The `.feather` files use Apache Arrow format; `extracts_to_feather.R` uses the `arrow` R package with `haven` for label preservation
