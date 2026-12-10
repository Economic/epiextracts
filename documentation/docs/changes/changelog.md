# Changelog

If you use the EPI extracts for your research, please cite them as

!!! note "Suggested citation for EPI microdata extracts"
    Economic Policy Institute. {{ year }}. Current Population Survey Extracts, Version {{ version }}, https://microdata.epi.org.

## Recent changes
### Version 2026.12.10 -- 2026-12-10
#### Added
* November 2026 extracts
### Version 2026.11.12 -- 2026-11-12
#### Added
* October 2026 extracts
### Version 2026.10.13 -- 2026-10-13
This release rebuilds the March (ASEC) extracts for all years and extends them through 2026. Weighted estimates and some variable names differ from prior versions; see [March (ASEC) extracts](../methodology/asec.md).
#### Added
* September 2026 extracts
* March (ASEC) extracts for 2019–2026
* New March (ASEC) variables, including official and Supplemental Poverty Measure (SPM) poverty, health insurance coverage, and prior-year work, earnings, and income. See [new variables](../methodology/asec.md#new-variables).
#### Modified
* March (ASEC) extracts for 1962–2018 have been rebuilt. See [what changed](../methodology/asec.md#changes).
* `marchwgt` has been renamed to `asecwgt`.
* `faminc` (Basic Monthly/ORG) has been renamed to `i_faminc`, and `faminc_det` to `i_faminc_det`. `faminc` is now continuous family income in the March (ASEC) extracts. Users relying on `faminc` in the Basic Monthly or ORG extracts should update references to `i_faminc`.
* `asecwgt`, `hhwgt`, and `famwgt` (March/ASEC) now use the same population controls as Census's published historical income tables, so weighted estimates for 1980, 1993, 2011, 2021, and 2025 will not match prior versions. See [weights](../methodology/asec.md#weights).
#### Fixed
* Basic Monthly `famwgt` (January 1994–present) and `hhwgt` (January–March 1994 and September 1995–present) were 10,000 times too small because the CPS weights' implied decimals were applied twice. In 2000–2002, `famwgt` and `hhwgt` remain on the original 1990-based population controls, since Census's revised 2000-based weights cover person weights only.
* March (ASEC) `hhtype` was missing for 1988–1997.
* March (ASEC) `famwgt` scaling for 1963, 1964, and 1966 was inconsistent with `asecwgt`. See [weights](../methodology/asec.md#weights).
### Version 2026.9.11 -- 2026-09-11
#### Added
* August 2026 extracts
### Version 2026.8.13 -- 2026-08-13
#### Added
* July 2026 extracts
### Version 2026.7.8 -- 2026-07-08
#### Added
* June 2026 extracts
### Version 2026.6.10 -- 2026-06-10
#### Added
* May 2026 extracts
#### Modified
* `hoursvary` has been renamed to `hoursvary1` (hours vary, main job). Two new variables have been added: `hoursvary2` (hours vary, other job) and `hoursvaryt` (hours vary, all jobs combined). Users relying on `hoursvary` should update references to `hoursvary1`.
* Fixed `occcode` to replace negative source values with missing. Negative values in the underlying CPS variables indicate "not in universe" and were previously stored as invalid occupation codes.
* Corrected availability of `union`, `unmem`, and `uncov` — these variables are not available in the CPS Basic Monthly sample and were erroneously listed as such.
* Fixed a documentation error in `weekpay`: the original top-code value of $1,923/week applied from 1989–1997, not 1986–1997 as previously noted.
### Version 2026.5.14 -- 2026-05-14
#### Added
* April 2026 extracts
#### Modified 
* Fixed `veteran` to correctly populate for CPS Basic Monthly 1976–1981. Previously, `veteran` was missing for these years because the recode was inadvertently dependent on earner/ORG information being present. Thanks to Ben Zipperer for flagging this error!
### Version 2026.4.13 -- 2026-04-13
#### Added
* March 2026 extracts
### Version 2026.3.11 -- 2026-03-11
#### Added
* February 2026 extracts
#### Modified
* January 2026 data was re-released by Census to reflect 2026 population controls, that were initially delayed. As a result, weighted estimates for January 2026 from this version will not match the prior version. 
### Version 2026.2.12 -- 2026-02-12
#### Added
* January 2026 extracts
#### Modified
* Modified `mind16` to recode horticulture/landscaping services in pre-2003 data as a Business Services. 
### Version 2026.1.6 -- 2026-01-06
#### Added
* December 2025 extracts. Note that due to the 2025 government shutdown a full-year of 2025 data will consist of 11 months as data was not collected in October 2025.
### Version 2025.12.18 -- 2025-12-18
#### Added
* November 2025 extracts. Note that due to the 2025 government shutdown, October data were not collected.
#### Modified
* Modified `pubfed`, `pubst`, and `publoc` to include 1983–1988 data. See [commit](https://github.com/Economic/epiextracts/commit/479dff9a684d44147c5644034de24b7952285713).
### Version 2025.11.21 -- 2025-11-21
#### Added
* September 2025 extracts
### Version 2025.9.11 -- 2025-09-11
#### Added
* August 2025 extracts
### Version 2025.8.8 -- 2025-08-08
#### Added
* July 2025 extracts
### Version 2025.7.10 -- 2025-07-10
#### Added
* June 2025 extracts
### Version 2025.6.11 -- 2025-06-11
#### Added
* May 2025 extracts
#### Modified 
* Updated with re-released April 2025 CPS microdata due to some [weighting and geography issues](https://www.census.gov/programs-surveys/cps/data/datasets/cps-basic-footnotes.html).
### Version 2025.5.8 -- 2025-05-08
#### Added
* April 2025 extracts
### Version 1.0.63 -- 2025-04-09
#### Added
* March 2025 extracts
* `faminc_det` : Family income with detailed grouping
### Version 1.0.62 -- 2025-03-13
#### Added
* February 2025 extracts
### Version 1.0.61 -- 2025-02-13
#### Added
* January 2025 extracts
* `ind22` : 2022 Census industry recodes (changes apply to data starting in 2025)
* `occ25` : 2025 Census occupational recodes (changes apply to data starting in 2025)
* `diffdress` : diffulty dressing or bathing
* `differrands` : difficulty running errands alone
* `diffhear` : deaf or hearing difficulty
* `diffmemory` : difficulty remembering, concentrating, or making decisions
* `diffphysical` : difficulty walking or climbing stairs
* `diffvision` : blind or difficulty seeing
* `difficulty` : difficulty indicator
* `tc_earnhour` : flag for hourly topcode status
#### Modified
* Fixed error that mishandled the topcoding change for weekly and hourly pay introduced to the CPS basic monthly files starting in April 2023. This error exists in the EPI CPS extracts from version 1.0.41 to version 1.0.60. Users relying on estimates for 2023 or 2024 using `wage`, `wageotc`, or `weekpay` in these versions should redownload the latest version of the data. See [wage methodology](../methodology/wagevariables.md) for more details.
* Fixed labeling errors in `ind17` to be consistent with the relevant [census codebook](https://www2.census.gov/programs-surveys/cps/datasets/2024/basic/2024_Basic_CPS_Public_Use_Record_Layout_plus_IO_Code_list.txt), Industry and Occupation appendix. See [commit](https://github.com/Economic/epiextracts/commit/d796e8d062b37835f2cee045b05fffd1db6d10e0) for details.
### Version 1.0.60 -- 2025-01-15
#### Added 
* December 2024 extracts
### Version 1.0.59 -- 2024-12-12
#### Added
* November 2024 extracts
### Version 1.0.58 -- 2024-11-25
#### Added
* October 2024 extracts
* Included two variables,`telework` and `hourslwtw`, from the [Telework/Covid-19](https://www.census.gov/data/datasets/time-series/demo/cps/cps-supp_cps-repwgt/telework-cps-covid.html) supplement. From October 2022 to May 2024, variables related to telework were only available in this supplement file. Starting in [June 2024](https://www.census.gov/programs-surveys/cps/data/datasets/cps-basic-footnotes.html), the telework variables were incorporated in the basic monthly CPS.
#### Modified
* Fixed title error for occupational code 4610 in `occ10`. See [commit](https://github.com/Economic/epiextracts/commit/81ad48d3eec676ed94e9fe49ec52501e656d08ed) for details. Thanks to Emma Cohn for spotting this error!
### Version 1.0.57 -- 2024-10-11
#### Added
* September 2024 extracts
### Version 1.0.56 -- 2024-09-13
#### Added
* August 2024 extracts
#### Modified
* Fixed error in defining `mocc10` to account for changing occupation codes in 2020, modified `mocc10` to include occupation codes that were previously erroneously excluded. See [commit](https://github.com/Economic/epiextracts/commit/f646c37cd9c2b329035c77b51e82c262432dd270#diff-eb3c834281425bb265a1ffc0fd741e846b529d9e164840a527aa84cd1353b932) for details. Thanks to Stevie Marvin for spotting this error!
### Version 1.0.55 -- 2024-08-09
#### Added
* July 2024 extracts
### Version 1.0.54 -- 2024-07-12
#### Added
* June 2024 extracts
### Version 1.0.53 -- 2024-06-12
#### Added
* May 2024 extracts
### Version 1.0.52 -- 2024-05-10
#### Added
* April 2024 extracts
### Version 1.0.51 -- 2024-04-23
#### Added 
* documentation for `occcode` - original census occupation code, not harmonized over time
#### Modified
* v1.0.50 introduced an error where occupation codes for `occ70` through `occ18` were missing. This update rectified an issue where the occupation variables relied on code erroneously included in the generation of `occ70` instead of `occcode` to create those variables. Thanks to Hilary Wething for spotting this error!
### Version 1.0.50 -- 2024-04-11
#### Added
* March 2024 extracts
#### Modified
* Fixed documentation error in `earnhour` to be consistent with the underlying variable name change. Change occurred in [March 2021](https://www.census.gov/programs-surveys/cps/data/datasets/cps-basic-footnotes.html).  
### Version 1.0.49 -- 2024-03-18
#### Added
* February 2024 extracts
#### Modified
* Fixed labeling errors in `occ90` to be consistent with the relevant [census codebook](https://www2.census.gov/programs-surveys/cps/techdocs/cpsmar96.pdf), appendix B. This impacts value labels for `occ90` from 1992 to 2002 in the basic monthly and ORG data. Thank you to John Schmitt for discovering and notifying EPI of this error!
    * label for occupation code 021 was "Business and promotion managers", now "Managers, service organizations, n.e.c"
    * label for occupation code 034 was "Supervisors and proprietors, sales occupation", now "Business and promotion agents"
    * label for occupation code 243 was "Supervisors--forestry", now  "Supervisors and proprietors, sales occupation"
### Version 1.0.48 -- 2024-02-14
#### Added
* January 2024 extracts
### Version 1.0.47 -- 2024-01-10
#### Added
* December 2023 extracts
### Version 1.0.46 -- 2023-12-15
#### Added
* November 2023 extracts
### Version 1.0.45 -- 2023-11-16
#### Added
* October 2023 extracts
### Version 1.0.44 -- 2023-10-12
#### Added
* September 2023 extracts
### Version 1.0.43 -- 2023-09-18
#### Added
* August 2023 extracts
### Version 1.0.42 -- 2023-08-16
#### Added
* July 2023 extracts
#### Modified
* `hoursvary` was only 1 and missing in prior versions. Now has value of 0 when hours do not vary.
### Version 1.0.41 -- 2023-08-02
#### Added
* April, May, June 2023 extracts
#### Modified
* `weekpay` has been adjusted to reflect the [new topcoding](https://www2.census.gov/programs-surveys/cps/methodology/improving-disclosure-avoidance-puf-v2.pdf) procedures from Census. See more about how we deal with this in the [wage variables methodology](../methodology/wagevariables.md)
### Version 1.0.40 -- 2023-04-24
#### Added
* March 2023 extracts
### Version 1.0.39 -- 2023-03-17
#### Added
* February 2023 extracts
### Version 1.0.38 -- 2023-02-27
#### Added
* January 2023 extracts
### Version 1.0.37 -- 2023-01-12
#### Added
* December 2022 extracts
### Version 1.0.36 -- 2022-12-08
#### Added
* November 2022 extracts
### Version 1.0.35 -- 2022-11-10
#### Added
* October 2022 extracts
### Version 1.0.34 -- 2022-10-13
#### Added
* September 2022 extracts
#### Modified 
* Fixed typo in `minsamp` documentation
### Version 1.0.33 -- 2022-09-09
#### Added
* August 2022 extracts
### Version 1.0.32 -- 2022-08-10
#### Added
* July 2022 extracts
### Version 1.0.31 -- 2022-07-18
#### Added
* June 2022 extracts
### Version 1.0.30 -- 2022-06-08
#### Added
* May 2022 extracts
### Version 1.0.29 -- 2022-05-11
#### Added
* April 2022 extracts
### Version 1.0.28 -- 2022-04-06
#### Added
* March 2022 extracts
### Version 1.0.27 -- 2022-03-10
#### Added
* February 2022 extracts
### Version 1.0.26 -- 2022-02-17
#### Added
* January 2022 extracts
### Version 1.0.25 -- 2022-01-14
#### Added
* December 2021 extracts
### Version 1.0.24 -- 2021-12-08
#### Added
* November 2021 extracts
### Version 1.0.23 -- 2021-11-15
#### Added
* October 2021 extracts
### Version 1.0.22 -- 2021-10-14
#### Added
* September 2021 extracts
### Version 1.0.21 -- 2021-09-09
#### Added
* August 2021 extracts
### Version 1.0.20 -- 2021-08-11
#### Added
* July 2021 extracts

### Version 1.0.19 -- 2021-07-12
#### Added
* June 2021 extracts
#### Modified
* March 2021 CPS Basic data had missing wage values. A modified file was uploaded by Census (https://www2.census.gov/programs-surveys/cps/datasets/2021/basic/may21pub.zip). v1.0.19 incorporates this new file for March. 
### Version 1.0.18 -- 2021-06-09
#### Added
* May 2021 extracts

## Recent changes
### Version 1.0.17 -- 2021-05-13
#### Added
* April 2021 extracts

#### Modified 
* Minor coding changes to `mind16` suggested by Brain Dew (see here: https://github.com/Economic/epiextracts/pull/163)
### Version 1.0.16 -- 2021-04-08
#### Added

* March 2021 extracts

#### Modified

* Minor coding error that caused `occ10` to exist beyond 2019. This has been fixed 
### Version 1.0.15 -- 2021-03-09
#### Added

* February 2021 extracts

### Version 1.0.14 -- 2021-02-11
#### Added

* January 2021 extracts
### Version 1.0.13 -- 2021-01-13

#### Added

* December 2020 extracts

### Version 1.0.12 -- 2020-12-10

#### Added

* November 2020 extracts

### Modified

* January-July 2020 basic monthly CPS were re-released by Census to fix a small occupation coding error. These changes to the data have been incorporated in v1.0.12 (https://www.census.gov/programs-surveys/cps/technical-documentation/user-notes/cpsbasic_2020_01.html)

### Version 1.0.11 -- 2020-11-12

#### Added

* October 2020 extracts

#### Modified
* `cmpwgt` and `finalwgt` - changed instances where weights had a value of zero to be missing instead 

### Version 1.0.10 -- 2020-10-08

#### Added

* September 2020 extracts

### Version 1.0.9 -- 2020-09-09

#### Added

* August 2020 extracts

### Version 1.0.8 -- 2020-08-13

#### Added

* July 2020 extracts

### Version 1.0.7 -- 2020-07-10

#### Added

* June 2020 extracts

### Version 1.0.6 -- 2020-06-26

#### Added
* `dlfstat` : detailed labor force status
* `emphrs` : reason not at work/hours last week
* `ftptstat` : full/part time work status
* `whyabsent` : reason absent from work
* `whyunemp` : reason for unemployment

### Version 1.0.5 -- 2020-06-12

#### Added

* May 2020 extracts

#### Fixed
* `ind12` - corrected availability; previously was available up to the most recent month of data, when it should have been available through 2019m12 


### Version 1.0.4 -- 2020-05-19

#### Fixed

* `otcamt` corrected (values were too low as they were incorrectly divided by 100); this correction also changes values of `wageotc`

### Version 1.0.3 -- 2020-05-13

#### Added

* April 2020 extracts

### Version 1.0.2 -- 2020-03-15

#### Added

* March 2020 extracts

#### Modified

* `mocc10` - modified to accomodate 2018 occupation recodes (applies to data starting in 2020)

### Version 1.0.1 -- 2020-03-13

#### Added

* January 2020 extracts
* February 2020 extracts
* `ind17` - 2017 Census industry recodes (changes apply to data starting in 2020)
* `occ18` - 2018 Census occupational classification (changes apply to data starting in 2020)

#### Modified

* Hourly wage limits for 2020 updated based on CBO inflation projections.
* `mind16` - modified to accomodate 2017 industry recodes (applies to data starting in 2020)

#### Fixed

* union, unioncov and unionmem no longer missing for January 1984 in the basic monthly/January 1983 in the ORG 
* `occ10` - fixed to start in January 2011 instead of April 2012.

### Version 1.0 -- 2020-01-15

#### Added

* December 2019 extracts

### Version 0.6.15 -- 2019-12-16

#### Added

* November 2019 extracts

### Version 0.6.14 -- 2019-11-18

#### Added

* October 2019 extracts

### Version 0.6.13 -- 2019-10-10

#### Added

* September 2019 extracts

### Version 0.6.12 -- 2019-09-13

#### Added

* August 2019 extracts

### Version 0.6.11 -- 2019-08-08

#### Added

* July 2019 extracts

### Version 0.6.10 -- 2019-07-12

#### Added

* June 2019 extracts

### Version 0.6.9 -- 2019-06-12

#### Added

* May 2019 extracts

### Version 0.6.8 -- 2019-05-14

#### Added

* April 2019 extracts

### Version 0.6.7 -- 2019-04-22

#### Fixed

* hhtype no longer missing for 1984-1993.

### Version 0.6.6 -- 2019-04-15

#### Added

* March 2019 extracts

### Version 0.6.5 -- 2019-03-19

#### Added

* February 2019 extracts

### Version 0.6.4 -- 2019-02-22

#### Added

* `agechild` - presence of own children, by age group

#### Modified

* Hourly wage limits for 2019 updated based on CBO inflation projections.

### Version 0.6.3 -- 2019-02-07

#### Added

* January 2019 extracts

### Version 0.6.2 -- 2019-01-31

#### Added

* December 2018 extracts: all data from 2018 updated.

### Version 0.6.1 -- 2019-01-21

#### Added

* `faminc`: family income category
* `famtype`: family type
* `famwgt`: family weight
* `famid`: family id
* `hhtype`: household type
* `hhid`: household id
* `personid`: person id

### Version 0.6.0 -- 2019-01-08

#### Added

* `famrel`: relationship to primary family
* `ownchild`: Number of own children in primary family
* `wbho_only`: White only, Black only, Hispanic, Other
* `wbo_only`: White only, Black only, Hispanic

#### Changed

* `renamed` wbonly to wbo_only
* `educ`: now categorizes "12th grade, no diploma" as LTHS

#### Fixed

* `gradeatn`: missing values corrected
