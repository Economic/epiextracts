# Deviations from the Stata pipeline

Every place the R pipeline deliberately does something different from the
Stata code, or doesn't (yet) do something it does. Add an entry before
porting anything that departs from Stata; the parity check assumes everything
not listed here matches.

## Deliberate differences

| Area | Stata | R | Why | Output effect |
|---|---|---|---|---|
| Top-code fix for 2023–2024 | `generate_weekpay.do`, then a separate manual `code/tc_fix.do` rewrite of the 2023/2024 files | One era-aware pass in `add_weekpay()` (`R/wages/topcode.R`) | No manual post-step to forget | None: parity matches the fixed files |
| Dictionary end date | `cpsbjun2024` capped at 2026m9 in `process_rawbasic.ado:131` | Open-ended in `select_dictionary()` | The cap marks how far it was tested, not a format change; Stata will fail on 2026m10 data | None for covered years |
| metstat eras | Separate 1994m1–1995m5 and 1995m9–2004m4 branches | One 2004m5 boundary | Both branches read the same raw column | None for 2000+ |
| Raw parsing | Converts each month to a `.dta` with the dictionary's columns | Parses every dictionary column once into `cache/raw/` parquet | Adding variables never re-parses raw files | None |
| March raw parsing, 1998+ | `process_rawmarch.ado` writes `cpsmarch_YYYY.dta` (NBER do files carry household/family fields down to persons; `merge`s add revised health insurance, SPM, current coverage, revised weights, 2018 bridge coverage) | `R/read/census_march.R` parses the raw files into the March cache: each person gets its household and family lines' fields; the same merges; CSV years (2019+) typed as `import delimited` does (decimals as float) | No Stata step before a new ASEC year | None: every column of 1998-2026 matches the `cpsmarch` files, and the extracts built from it are identical. Row order differs only within households in 1998-1999 and 2019+, where Stata's `merge m:1` sort leaves it arbitrary; nothing depends on it |
| NUL bytes in 1994-1997 raw files | `infile` reads each record whole; the field is missing | NULs are replaced with spaces before parsing (`without_nul_bytes()`) | readr would split the record at a NUL | None |
| Partial-year top-coding | One top-code pass over the whole trailing window | Each calendar year in the window top-coded separately | Same result whenever the window's years are 2025+ (no imputation, passthrough), which holds for every partial year the pipeline builds | None for 2026 |
| Price index for the wage limits | CPI-U-RS (`suppdata/cpiurs_extended.csv`), 2026 projected with CBO levels hardcoded in `create_extracts.ado` | Chained CPI-U, extended before 2000 with CPI-U-RS (`realtalk::c_cpi_u_extended_annual`, pinned in renv.lock); only the current partial year projected with CBO's CPI-U growth (`config/cpi_projection.yml`); `build_wage_bounds()` stops the build when a year with wages has no index value (decided 2026-11-23) | EPI's standard index; a year's annual C-CPI-U is out before its December CPS data, so complete years never use a projection | Wage limits identical up to 1999 (within a cent: the extended series is CPI-U-RS rescaled, rounded to 0.1), then lower: 2025 $1.17–$234.82 instead of $1.26–$252.84 (−7%). `wage`/`wageotc` between the two limits are set aside by the parity gate (`shared_wage_bounds()`), every other wage still compared. The docs figures deflate with the same index. Changelog note at cutover |
| March `a_earnhour`, 1988+ | Counts the allocation flag (`ahours`, then `aphrs`/`a1hrs`/`axhrs`) only when 1, but the March files code allocated as 4 from 1988 (1 through 1987; checked every year 1976–2026), so it is 0 for everyone 1988–2026 | Counts 1 and 4 (`march_allocated()`, decided 2026-11-23); `generate_a_earnhour.do` fixed the same way | The flag's coding changed; the item exists every year | About 1–3% of hourly earners allocated each year from 1988 instead of none; `parity_exceptions.csv` until the published files are rebuilt. Changelog note at cutover |
| Codes without meaning published as values (fixed 2026-11-25, the user's decision) | March `i_faminc`: raw `h_faminc` −1 shifted up to 0 (2000–2001, 46,334 people) and `hufaminc` −1/−2/−3 copied (2005–2009, 163,104); March `dlfstat` keeps `mlr`/`pemlr` 0 (not in universe, under 15; 1994+) and `mocc03` keeps `a_mjocc` 0 (2003+); Basic `gradehi` −1 from Unicon `grdhi` 0 (1983, 4,694); Basic `famid`/`famtype` −1 (2005, 2 each), `hhtype` −1 (1994, 3) | All set to missing (March `dlfstat`/`mocc03` as Basic already does) | Found by the labelled-values gate: codes with no label and no meaning | Values become missing; `parity_exceptions.csv` until the published files are rebuilt; Stata scripts unchanged (clean-up stage). Changelog note at cutover |
| `ind17`/`ind22` value labels (fixed 2026-11-25) | Label on 3191 (no such code) instead of 3291 "Machinery manufacturing, n.e.c. or not specified"; no label for 480 "Not specified type of mining" | Labels on 3291 and 480; `generate_ind17.do`/`generate_ind22.do` fixed the same way | Census 2017 and 2022 industry code lists | Labels only; `parity_metadata_exceptions.csv` until the published files are rebuilt. Changelog note at cutover |
| May 1980 `hoursuorg` (fixed 2026-11-25, the user's decision) | Copies Unicon `ernush`, which in the May 1980 file holds only the last digit of the hours (0 for 40 hours, 5-9 for 35-39) and is filled for 51,660 people, twice the earnings universe; the other May 1980 earnings variables are already set missing (`generate_weekpay.do`, `generate_wage_noadj.do`) | Missing in 1980 (`recode_hoursuorg_may`) | The same broken earnings block | Values become missing; `parity_exceptions.csv` until the published files are rebuilt. Repairing the whole 1980 earnings block is a later decision (plan). Changelog note at cutover |
| March `veteran`, 1963-1967 (fixed 2026-12-08, the user's decision) | `generate_veteran.do` counts Unicon `_vet` 1-8 as veterans and, for 1963-1967, `vet` 5-6 as nonveterans. The 1963 `vet` holds only codes 2, 7 and 9 (Unicon `_vet` 3, 5, 5), so every man is a veteran (all 1); in 1964-1967 `vet` 5 is peacetime service before June 1950 (`_vet` 8), counted as nonveteran | Missing in 1963, as in 1962; 1964-1967 only `vet` 6 is nonveteran (`recode_veteran_unicon_march`) | The 1963 item isn't veteran status (code 2 for 22% of men 14-19, against 1% of them veterans in 1964); the Unicon dictionary's 1963-67 codes list 5 as "Peace time only PB" | 1963 values become missing; 278-471 men a year (2-3% of veterans) become veterans in 1964-1967; `parity_exceptions.csv` until the published files are rebuilt. Changelog note at cutover |
| March usual hours before 2016 (fixed 2026-12-08, the user's decision) | `hoursuorg` copies `ernush`/`a_uslhrs` including 0, and `hoursut` (1998+) copies `a_uslhrs` including 0; `hoursvary` is 0 for everyone in years without a -4 code | Before 2016 a usual-hours 0 is missing (`march_usual_hours()`); `hoursvary` missing in 1994-1997 and 2002-2015 and for a 0 before 2016 (`march_hours_vary()`) | Until Census's 2016 codes (-1 not in universe, -4 hours vary) the item stores both as 0 (1979-1994 `hoursuorg`: everyone outside the earnings sample, about 140,000 a year); Unicon-era `hoursut` already treated 0 as missing, and Basic's 0s are answers (about 0.1%) | `hoursuorg` 1979-2015, `hoursut` 1998-2015 and `hoursvary` 1994-2015 values become missing; 2016 on unchanged; `parity_exceptions.csv` until the published files are rebuilt. Changelog note at cutover |
| March `hispanic` before 1971 (fixed 2026-12-08, the user's decision) | `generate_hispanic.do` starts every record at 0 and the March files have no Hispanic item before 1971, so everyone is 0 (not Hispanic) in 1962-1970 | Missing in 1962-1970 (`recode_hispanic_unicon_march`) | No question was asked; the docs already started March `hispanic` in 1971 | 1962-1970 values become missing; `wbho`, `wbhao` and the other race variables unchanged (a missing `hispanic` doesn't override); `parity_exceptions.csv` until the published files are rebuilt. Changelog note at cutover |
| ORG 1994-1997 Armed Forces members (fixed 2026-12-09, the user's decision) | `generate_orgwgt.do` copies `pworwgt`, which Census filled for Armed Forces members (`prpertyp` 3) in 1994-1997 only, and `sample_cpsorg.do` keeps everyone with a positive `orgwgt`, so 363-1,512 people a year with no basic weight, no labor force status and no earnings are in the ORG files | `orgwgt` missing for `prpertyp` 3 (`recode_orgwgt`), so they leave the ORG files | `orgwgt` is documented as summing to the civilian population; Census stopped weighting them in 1998 | ORG 1994-1997 lose those rows (about 0.4% of the `orgwgt` total); Basic `orgwgt` missing for them; no wage, hours or other value changes; `parity_exceptions.csv` (`(rows)` and `orgwgt`) until the published files are rebuilt. Changelog note at cutover |
| `hourslwtw` top code (fixed 2026-11-25) | Copies the telework supplement's `ptcovr2`, which reaches 100 (2022-2024, a few people a month) above the variable's 99+ label | Capped at 99, like the other hours variables | Its label | Inside the months the published files leave empty (2022m10-2024m5), so no parity exception |
| Telework supplement, 2022m10–2024m5 | `process_rawbasic.ado` merges it, but the published 2026.10.13 files have `telework`/`hourslwtw` all missing in those months | Merged from `<mon><yy>cpucvr_pub.zip` (own cache, `parse_telework()`), joined in `read_raw_year()` | The changelog documents these months; the published files lost them | Values where Stata has none; listed in `parity_exceptions.csv` so the gate reports but allows them |
| `hhwgt`/`famwgt`, 1994+ | Published 2026.10.13 files divide the raw weight by 10,000 although the dictionaries already apply its 4 decimals (fixed in `marchcps` commit 6efa92c, after those files were built) | Raw weight as read, except `hhwgt` 1994m4–1995m8 (dictionaries without the decimals) | Follows the fixed scripts | Values 10,000× the published ones; listed in `parity_exceptions.csv` |
| `.dta` writing | Stata `saveold, version(13)` after `compress` | `write_stata_dta()` (R/write/dta.R) writes format 117 directly, with the same storage types, labels and notes | haven can't write byte/int/float or notes; readstata13 can't write value labels on non-factors | None in Stata (`cf` matches), except below |
| Float precision of computed earnings | Stata computes from intermediates already stored as float | R computes in double, then stores float | R keeps full precision until storing | Last-digit float differences (relative ≤ 3e-7) in `wage_noadj`, `wageotc_noadj`, `weekpay`, `wage`, `wageotc` on about 3% of rows; within parity tolerance |
| Notes source (changed 2026-11-25) | Notes typed into each `generate_*.do` script; Basic/ORG/May share one set and list March sources too, and partial-year monthly files carry the previous year's notes (`append`) | Generated per sample (R/write/notes.R): source notes from each source's recode function and the months its raw columns exist (e.g. `age`: `peage` to 2012m4, `prtage` from 2012m5, where Stata said 2013), an availability note from the data, then the hand-written caveats (`variable_caveats.csv`, 292 of the 1,247 Stata notes); written when stamping | Hand-kept notes drift from the code; the source notes had errors (Basic `ptecon` listed a March source) | Note wording and numbering differ in every .dta file; each sample's files list only its own sources. Changelog note at cutover |
| Unicon era (1976-1993) | Era branches inside each `generate_*.do`, switched by `$date`, `$earnerinfo` and `$basicfile` | A second function per variable (`fn_unicon` in variables.csv, R/recode/unicon_basic.R); each year runs one era's functions; the file flags come from the cached file name | One rule set per era, so the verified Census-era code is untouched | None |
| Values beyond float range | Stata stores every generated variable as float/byte/int/long, so a value above about 1.7e38 becomes missing when stored | `stata_store()` applies the same at every computed column | Unicon's own missing code (about 1.75e100, in `ernwgt` and `famwgt` from 1985) must become missing, as in Stata | None |
| 1976-1977 geography | `generate_statefips.do` sets `statefips`, `statecensus`, `division` and `region` missing on purpose for Basic/ORG and May before 1978 ("some codes in 1976 do not match Unicon documentation") | Reproduced: missing before 1978 (kept, decided 2026-11-23) | The raw `state` has 26 codes in 1976–1977, matching neither Unicon's 51-state scheme (Appendix A.2, documented from 1977) nor the 1973–1976 grouped scheme (A.3); they look like full-scheme codes with neighbouring states folded in, but that is undocumented | None |
| 1978-1993 column order | The geocode merge leaves `statefips` before `division`/`region` and `statecensus` after them | `export_columns()` swaps the two for those years | Matches the published files | None |
| `indcode` in Basic, ORG and May (added 2026-12-02, the user's decision) | `generate_indcode.do` creates it for every sample, but the published Basic, ORG and May files don't have it (March only) | Exported in every sample, just before `ind70` (`variables.csv`) | Users can read a person's original industry code without knowing which classification (`ind70`-`ind22`) holds it that year | A new column in Basic, ORG and May; no value labels (codes span several classifications); listed as a new column in `parity_metadata_exceptions.csv`. Changelog note at cutover |
| `mocc10` code ranges | 825 lines of `replace ... if` in `generate_mocc10.do` | `crosswalks/mocc10.csv` (542 ranges, generated by `scripts/convert_mocc10.R`), applied in script order | Data, not code; editable without touching R | None |
| March `hoursuorg` from 1995 | `if ernel == 1 {` (`prerelg` from 1998) in `generate_hoursuorg.do` is a block `if`: Stata reads only the first record, which the geocode merge's unstable sort picks, so it fills all rows or none, and the years change between builds (2026.10.13: 1996, 2000, 2006, 2011, 2014; 2026.11.12: 1996, 2008, 2010, 2021) | Hours for the earnings sample (`ernel`/`prerelg` == 1) row by row, every year from 1995 (`recode_hoursuorg_*_march()`, decided 2026-11-18) | Stata's result can't be reproduced, even by Stata; the per-row condition is the evident intent | Differs from every published year from 1995; listed in `parity_exceptions.csv`. Stata fix: `replace hoursuorg = ernush if ernel == 1` (and `= a_uslhrs if prerelg == 1`); changelog note at cutover |
| Wage adjustments on Basic | `adjust_wages.do` runs on the Basic file and the ORG file separately | `build_extract_year()` runs the `wages` stage on each sample's table | Same as Stata; 2023–2024 monthly maxima come from the table being adjusted, as in `tc_fix.do` | None |

## Not yet ported (known gaps)

| Gap | Affects | Plan phase |
|---|---|---|

## Open decisions

- **Stata quirks**, decided while porting Basic/ORG (Phase 3):
  - *Reproduced:* `tc_weekpay`/`a_weekpay` reference `weekpay` before it
    exists, so Stata abbreviates to `weekpay_noadj`; R reads `weekpay_noadj`.
  - *Reproduced:* the race variants read the `ptdtrace` that
    `generate_wbho.do` creates from `prdtrace` in 2004m5–2005m7; R has a
    `ptdtrace` intermediate (`recode_ptdtrace()`) every race variable reads.
  - *Reproduced:* `wageotc_noadj` checks `peernhro` but divides by
    `hoursuorg`; the two are equal whenever the check passes.
  - *Reproduced:* unguarded comparisons where Stata treats missing as +∞
    (e.g. `hoursvary2 = 0 if pehrusl2 >= 0`), via `as_stata()`.
  - *Ported from `marchcps`:* the published 2026.10.13 extracts were built
    from the `marchcps` branch (`i_faminc`, `i_faminc_det`, `hoursvary`,
    published column order), so its `generate_*.do` scripts are the source.
  - *March/May:* `marchwgt` is never run; `generate_finalwgt.do` reads the
    March weight under `$maycps`, so March `finalwgt` is missing (reproduced).
- **March quirks, reproduced (Phase 5.3)**; fixing any of them is a Phase 7
  decision, made for both pipelines:
  - Storage of the 2011 SPM amounts: `generate_spm*.do` create the columns
    as `byte`, and `replace` promotes them as it meets values in row
    order: a large whole number first gives `long`, then `double` once a
    value with cents arrives; a value with cents first gives `float`
    (confirmed in Stata 14). The row order follows the geocode merge's
    unstable sort, so `spmresources`/`spmfedtax` are double in 2011 and
    float in the other years. R stores the published years' doubles from a
    list (`double_storage` in R/write/output.R); every other year is float.
  - `statecensus` in 1998–2000 is Census's `hg_st60` renamed: it is the
    first column and carries full state names as value labels
    (`value_label_overrides`, `statecensus_first_years` in R/core/registry.R).
  - 1962 geography is missing (the merge keeps only unmatched rows), as
    for Basic 1976–1977.
  - 1962 race codes (0 white, 1 black, 2 other) go through the 1963 rules
    in `wbho`/`wbho_only`, so white is missing and black/other read as
    white/black; `raceorig`/`wbo_only` have their own 1962 rules.
  - `wbhom`/`wbhaom`: the 2003 window ends at 2012m1, so March 2012 is
    missing. `wbo_only` 1988–1995 leaves American Indian (race 3) missing.
  - No branch, so missing: `i_faminc` 1989, `famrel` 1968–1987,
    `a_weekpay` (it reads `weekpay`, abbreviated to `weekpay_noadj`, which
    is missing in March), `hoursu1`, the `hoursvary*` items,
    `i_faminc_det`, `tc_earnhour` and the disability items.
  - Note/label typos: `pubfed` (class6 vs class8), `schenrl` (1993 vs 1984),
    `difficulty` ("Doesn't not"). Labels are copied as published, typos
    included; fixing them is a docs decision (Phase 5).
