
version 17.0
clear all
set more off

/*
Build a daily recreational-regulation panel from regulation_intervals.csv.

Output unit: date x state x fishing mode.
States: ME, NH, MA, RI, CT, NY, NJ, DE, MD, VA, NC.
Modes: private, shore, for_hire.
Years: 2002-2025.

Closed-season convention:
  open_* = 0
  bag_*  = 0
  min_* and max_* are missing

If the source PDF contains no information for a species-state-year-mode:
  missingdoc_* = 1
  regulatory fields remain missing rather than being coded as closed.
*/

* Change this directory to the folder containing regulation_intervals.csv.
global input_dir "E:\Lou_projects\rec_regulations_documents"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

********************************************************************************
* 1. Create a complete daily skeleton
********************************************************************************
clear 
set obs 24
generate int year = 2001 + _n

expand 11
bysort year: generate byte state_id = _n
generate  state = ""
replace state = "ME" if state_id == 1
replace state = "NH" if state_id == 2
replace state = "MA" if state_id == 3
replace state = "RI" if state_id == 4
replace state = "CT" if state_id == 5
replace state = "NY" if state_id == 6
replace state = "NJ" if state_id == 7
replace state = "DE" if state_id == 8
replace state = "MD" if state_id == 9
replace state = "VA" if state_id == 10
replace state = "NC" if state_id == 11

expand 3
bysort year state: generate byte mode_id = _n
generate  mode = ""
replace mode = "private"  if mode_id == 1
replace mode = "shore"    if mode_id == 2
replace mode = "for_hire" if mode_id == 3

generate int ndays = mdy(12, 31, year) - mdy(1, 1, year) + 1
expand ndays
bysort year state mode: generate int date = mdy(1, 1, year) + _n - 1
format date %td

drop state_id mode_id ndays
order date year state mode
sort date state mode
keep if year>=2010
keep if inlist(state, "ME", "MA", "NH")
drop if mode=="shore"
tempfile base
save `base'


* import the regulations intervals tables and remove unnecessary rows, i.e.:
	*designated shore sites, pilot programs, non-GoM states 
	
import delimited using "$input_dir/sf_scup_bsb_blue_regulation_intervals.csv", clear varnames(1) stringcols(_all)
destring year, replace 
tempfile sf_scup_bsb_blue
save `sf_scup_bsb_blue', replace

import delimited using "$input_dir/striped_bass_regulation_intervals.csv", clear varnames(1) stringcols(_all)
keep if inlist(state, "ME","NH", "MA")
expand 2 if year=="2024", gen(dup)
replace year="2025" if dup==1 
drop dup
replace source_note = "personal communication with EF" if year=="2025"
destring year, replace 
tempfile striper
save `striper', replace 

import delimited using "$input_dir/winter_flounder_regulation_intervals.csv", clear varnames(1) stringcols(_all)
destring year, replace 
tempfile winter_flounder
save `winter_flounder', replace 

import delimited using "$input_dir/tautog_regulation_intervals.csv", clear varnames(1) stringcols(_all)
destring year, replace 
tempfile tautog
save `tautog', replace 

import delimited using "$input_dir/bluefin_tuna_regulation_intervals.csv", clear varnames(1) stringcols(_all)
destring year, replace 
replace species="bluefintuna"
tempfile bluefin_tuna
save `bluefin_tuna', replace 

import delimited using "$input_dir/cod_haddock_regulation_intervals.csv", clear varnames(1) stringcols(_all)
destring year, replace 
replace species="atlanticcod" if species=="cod"
tempfile cod_haddock
save `cod_haddock', replace 

*manually create regulation interval datasheets for certain species based on discussions with experts on those species:
	*HMS (bluefin tuna, shortfin mako, and blueshark) 
	*groundfish (pollock, acadian redfish, whiting*) 
	
* Cliff Hutt 7/30/26:"For both mako and blue shark species, we have had a 54" minimum size limit going back to 1999 along with an aggregate vessel limit of 1 shark across all shark species, minus a few smaller species (smooth dogfish, Atlantic sharpnose, and bonnethead).  These regulations have remained in place for blue sharks ever since.  When shortfin mako were assessed as overfished in 2017, we began a series of actions that raised their minimum size limit until the fishery was eventually closed in July 2022.  In 2018, an emergency rule raised the shortfin mako size limit to 83" straight FL for that season, and then in March 2019 we set separate minimum sizes for males (71" for males and 83" for females) in order to stear harvest towards the smaller male sharks (at 83" more than 75% of the harvest were larger females).  Finally, in July 2022 we closed the shortfin mako fishery entirely to comply with the latest recommendation from ICCAT.
	*------------------------------------------------------------
* Manually create HMS regulation intervals
* Blue shark and shortfin mako
* States: ME, NH, MA
* Modes: private, shore, for_hire
* Years: 2002-2025
*------------------------------------------------------------
*------------------------------------------------------------
* Create common state x mode x year skeleton
*------------------------------------------------------------

clear
set obs 24
gen int year = 2001 + _n

expand 3
bysort year: gen byte state_id = _n
gen  state = ""
replace state = "ME" if state_id == 1
replace state = "NH" if state_id == 2
replace state = "MA" if state_id == 3

expand 3
bysort year state: gen byte mode_id = _n
gen  mode = ""
replace mode = "private"  if mode_id == 1
replace mode = "shore"    if mode_id == 2
replace mode = "for_hire" if mode_id == 3

drop state_id mode_id

tempfile groundfish_skeleton
save `groundfish_skeleton', replace

*------------------------------------------------------------
* BLUE SHARK
*
* 54-inch minimum size and aggregate 1-shark vessel limit
* throughout 2002-2025.
*
* Note: bag_limit = 1 is being used as the regulation value
* for the panel, but technically this is an aggregate shark
* vessel limit rather than a species-specific blue shark bag.
*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "blueshark"
gen  start_month = "1"
gen  start_day = "1"
gen  end_month = "12"
gen  end_day = "31"

gen  min_size = "54"
gen  max_size = ""
gen  bag_limit = "1"

gen  priority = "1"
gen  needs_review = "1"
gen  period_imprecise = "0"

gen  source_note = "Expert consultation 7/30/2026: 54-inch minimum size since at least 1999; aggregate vessel limit of 1 shark across regulated shark species. Blue shark regulations unchanged."

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile blueshark
save `blueshark', replace


*------------------------------------------------------------
* SHORTFIN MAKO
*
* 2002-2017: 54-inch minimum
* 2018:      83-inch minimum
* 2019-Jun 2022: sex-specific 71" male / 83" female;
*                simplified here to 71-inch minimum
* Jul 2022 onward: closed
*
* Exact July 2022 closure date not supplied by source.
* Assume July 1 temporarily and flag period_imprecise.
*------------------------------------------------------------

use `groundfish_skeleton', clear
keep if year <= 2022 //add the closure after compiling all the regs

gen  species = "shortfin_mako"
gen  start_month = "1"
gen  start_day = "1"
gen  end_month = "12"
gen  end_day = "31"

gen  min_size = "54"
replace min_size = "83" if year == 2018
replace min_size = "71" if inrange(year, 2019, 2022)

gen  max_size = ""
gen  bag_limit = "1"

* In , only retain the approximate pre-closure interval
replace end_month = "6" if year == 2022
replace end_day = "30" if year == 2022

gen  priority = "1"
gen  needs_review = "0"
replace needs_review = "1" if year >= 2019

gen  period_imprecise = "0"
replace period_imprecise = "1" if year == 2022

gen  source_note = "Expert consultation 7/30/2026: 54-inch minimum through 2017; 83-inch minimum in 2018; beginning March 2019 minimum was 71 inches for males and 83 inches for females. Sex-specific rule simplified to 71 inches for this panel; aggregate vessel limit of 1 shark."
replace source_note = source_note + " Fishery closed in July 2022; exact effective date was not provided, so open interval is provisionally coded through June 30." if year == 2022

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile shortfin_mako
save `shortfin_mako', replace

*------------------------------------------------------------
* Add documented shortfin mako closure intervals
*------------------------------------------------------------

use `groundfish_skeleton', clear
keep if inrange(year, 2022, 2025)

gen species = "shortfin_mako"
gen start_month = "1"
gen start_day = "1"
gen end_month = "12"
gen end_day = "31"

replace start_month = "7" if year == 2022

gen min_size = ""
gen max_size = ""
gen bag_limit = "0"
gen priority = "1"
gen needs_review = "0"
gen period_imprecise = "0"
replace period_imprecise = "1" if year == 2022

gen source_note = "Expert consultation 7/30/2026: shortfin mako recreational fishery remained closed following the July 2022 closure."
replace source_note = "Expert consultation 7/30/2026: shortfin mako fishery closed in July 2022; exact effective date not provided, provisionally coded beginning July 1." if year == 2022

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile shortfin_mako_closed
save `shortfin_mako_closed'

use `shortfin_mako', clear
append using `shortfin_mako_closed'
save `shortfin_mako', replace

*------------------------------------------------------------
* LITTLE TUNNY / FALSE ALBACORE
*
* Open all year
* No minimum size
* No maximum size
* No possession limit
*
* MA implemented size/bag restrictions in 2026,
* outside the 2002-2025 analysis period.
*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "littletunny"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size  = ""
gen  max_size  = ""
gen  bag_limit = ""

gen  priority = "1"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "No recreational minimum size, maximum size, possession limit, or seasonal restriction during the 2002-2025 analysis period. Massachusetts implemented recreational size and bag limits beginning in 2026, outside the analysis period."

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile little_tunny
save `little_tunny', replace


*------------------------------------------------------------
* Bonito
*
* Open all year
* No minimum size
* No maximum size
* No possession limit
*
* MA implemented size/bag restrictions in 2026,
* outside the 2002-2025 analysis period.
*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "atlanticbonito"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size  = ""
gen  max_size  = ""
gen  bag_limit = ""

gen  priority = "1"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Web search"

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile atlanticbonito
save `atlanticbonito', replace


*------------------------------------------------------------
* Combine littletunny & bonito - same regs, often caught together
*
* Open all year
* No minimum size
* No maximum size
* No possession limit
*
* MA implemented size/bag restrictions in 2026,
* outside the 2002-2025 analysis period.
*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "littletunny_bonito"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size  = ""
gen  max_size  = ""
gen  bag_limit = ""

gen  priority = "1"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Web search"

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile littletunny_bonito
save `littletunny_bonito', replace

*------------------------------------------------------------
* Silver hake (whiting)
*
* Open all year
* No minimum size
* No maximum size
* No possession limit

*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "silverhake"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size  = ""
gen  max_size  = ""
gen  bag_limit = ""

gen  priority = "0"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Consultation with Ribin Frede"

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile silverhake
save `silverhake', replace


*------------------------------------------------------------
* Cusk
*
* Open all year
* No minimum size
* No maximum size
* No possession limit

*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "cusk"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size  = ""
gen  max_size  = ""
gen  bag_limit = ""

gen  priority = "0"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Web search"

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile cusk
save `cusk', replace

*------------------------------------------------------------
* Pollock and Acadian redfish
*
* Source: consultation with colleague
*
* Both species:
*   Open season: all year
*   Possession limit: unlimited
*
* Pollock:
*   Minimum size = 19 inches
*   Implemented in 1989
*
* Acadian redfish:
*   Minimum size = 9 inches
*   Implemented in 1989
*
* States: ME, NH, MA
* Modes: private, shore, for_hire
* Years: 2002-2025

*------------------------------------------------------------
* POLLOCK
*
* Minimum size: 19 inches
* Open all year
* Unlimited possession
* Regulation in place since 1989
*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "pollock"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size  = "19"
gen  max_size  = ""

* Leave missing because possession is unlimited
gen  bag_limit = ""

gen  priority = "1"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Expert consultation: recreational fishery open all year; 19-inch minimum size implemented in 1989 for commercial and recreational fisheries; possession limit unlimited. Filleting at sea permitted if some skin remains and fillets are consistent in size with legal-size fish."

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile pollock
save `pollock', replace


*------------------------------------------------------------
* ACADIAN REDFISH
*
* Minimum size: 9 inches
* Open all year
* Unlimited possession
* Recreational minimum size unchanged since 1989
*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "redfish"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size = "9"
gen  max_size = ""

* Leave missing because possession is unlimited
gen  bag_limit = ""

gen  priority = "1"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Expert consultation: recreational fishery open all year; 9-inch recreational minimum size implemented in 1989 and unchanged thereafter; possession limit unlimited. Commercial minimum changed to 7 inches in 2013 but recreational minimum remained 9 inches. Recreational vessels remain subject to the Whaleback Cod Spawning Protection Area."

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile acadian_redfish
save `acadian_redfish', replace


*------------------------------------------------------------
* Combine redfish, pollock, cusk, and silver hake 
*
* Open all year
* minimum size vary by species 
* No maximum size
* No possession limit

*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "redpolshakecusk"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size  = ""
gen  max_size  = ""
gen  bag_limit = ""

gen  priority = "1"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Web search and consultation with expert"

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile redpolshakecusk
save `redpolshakecusk', replace




*------------------------------------------------------------
* Yellowfin tuna 
*
* Minimum size: 27 inches
* Open all year
* 3 fish bag limit
*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "yellowfintuna"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size = "27"
gen  max_size = ""

gen  bag_limit = "3"

gen  priority = "1"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Consultation with Cliff Hutt."

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile yellowfintuna
save `yellowfintuna', replace


*------------------------------------------------------------
* Mackerel  
*
* Minimum size: none
* Open all year
* 25 fish bag limit - need to update historical time series, 
*------------------------------------------------------------

use `groundfish_skeleton', clear

gen  species = "atlanticmackerel"

gen  start_month = "1"
gen  start_day   = "1"
gen  end_month   = "12"
gen  end_day     = "31"

gen  min_size = ""
gen  max_size = ""

gen  bag_limit = "25"

gen  priority = "1"
gen  needs_review = "0"
gen  period_imprecise = "0"

gen  source_note = "Web search."

order species year state mode start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise source_note

tempfile atlanticmackerel
save `atlanticmackerel', replace






append using  `cod_haddock'
append using  `little_tunny'
append using  `pollock'
append using  `acadian_redfish'
append using  `bluefin_tuna'
append using  `shortfin_mako'
append using  `blueshark'
append using  `winter_flounder'
append using  `sf_scup_bsb_blue'
append using  `striper'
append using  `tautog'
append using  `yellowfintuna'
append using  `atlanticmackerel'
append using  `atlanticbonito'
append using  `littletunny_bonito'
append using  `silverhake'
append using  `cusk'
append using  `redpolshakecusk'

keep if inlist(state, "ME", "NH", "MA")
drop if mode=="shore"

							       
							
				 			
							
* Edit varnames and vars, check for missing years
replace species="blackseabass" if species=="black_sea_bass"
replace species="atlanticcod" if species=="cod"
replace species="shortfinmako" if species=="shortfin_mako"
replace species="stripedbass" if species=="striped_bass"
replace species="summerflounder" if species=="summer_flounder"
replace species="winterflounder" if species=="winter_flounder"

keep if inrange(year, 2010, 2025)
tab source if species=="winterflounder"

drop if species=="winterflounder" & strmatch(source_note, "*Massachusetts SNE/MA stock unit*")==1
duplicates tag state mode species year, gen(dup)
sort species state mode  year

drop if species=="blackseabass" & year==2013 & mode=="for_hire" &  strmatch(source_note, "Massachusetts (Private and For-hire)")==1
drop if species=="blackseabass" & year==2014 & mode=="for_hire" & strmatch(source_note, "Massachusetts")==1

duplicates drop 
drop dup 

duplicates tag state mode species year, gen(dup)


levelsof species, local(specs)

foreach s of local specs {

    di "-----------------------------------"
    di "`s'"

    levelsof year if species=="`s'", local(years_present)

    local missing_years ""

    forvalues y = 2010/2025 {
        if !strpos(" `years_present' ", " `y' ") {
            local missing_years "`missing_years' `y'"
        }
    }

    if "`missing_years'" == "" {
        di "Missing years: none"
    }
    else {
        di "Missing years:`missing_years'"
    }
}

********************************************************************************
* 2. Expand each interval to daily observations and merge it to the skeleton
********************************************************************************
tempfile base1
save `base1', replace 

levelsof species, local(specs)

foreach sp of local specs {

    use `base1', clear
    keep if species == "`sp'"
    di as result "Processing `sp'"

    destring start_month start_day end_month end_day min_size max_size bag_limit priority needs_review period_imprecise, replace

    gen int start_date = mdy(start_month, start_day, year)
    gen int end_date = mdy(end_month, end_day, year)
    format start_date end_date %td

    preserve
        keep year state mode
        duplicates drop
        gen byte documented_`sp' = 1
        tempfile coverage_`sp'
        save `coverage_`sp''
    restore

    * Explicit interval status: missing bag can mean unlimited
    gen byte open_interval = 1
    replace open_interval = 0 if bag_limit == 0 & !missing(bag_limit)

    gen int interval_days = end_date - start_date + 1
    assert interval_days > 0 & interval_days < 367
    expand interval_days
    bysort species year state mode start_date end_date priority: gen int date = start_date + _n - 1
    format date %td

    * Remove exact duplicates
    duplicates drop year state mode date min_size max_size bag_limit priority needs_review period_imprecise source_note open_interval, force


    isid year state mode date

    keep year state mode date min_size max_size bag_limit needs_review period_imprecise source_note open_interval
    rename open_interval open_`sp'
    rename min_size min_`sp'
    rename max_size max_`sp'
    rename bag_limit bag_`sp'
    rename needs_review needsreview_`sp'
    rename period_imprecise imprecise_`sp'
    rename source_note note_`sp'

    tempfile daily_`sp'
    save `daily_`sp''

    use `base', clear
    merge m:1 year state mode using `coverage_`sp'', keep(master match) nogen
    merge 1:1 year state mode date using `daily_`sp'', keep(master match) nogen

    gen byte missingdoc_`sp' = missing(documented_`sp')
    replace open_`sp' = 0 if missing(open_`sp') & missingdoc_`sp' == 0
    replace bag_`sp' = 0 if open_`sp' == 0 & missingdoc_`sp' == 0
    replace min_`sp' = . if open_`sp' == 0 & missingdoc_`sp' == 0
    replace max_`sp' = . if open_`sp' == 0 & missingdoc_`sp' == 0
    replace needsreview_`sp' = 0 if missing(needsreview_`sp') & missingdoc_`sp' == 0
    replace imprecise_`sp' = 0 if missing(imprecise_`sp') & missingdoc_`sp' == 0

    drop documented_`sp'
    save `base', replace
}
********************************************************************************
* 3. Labels, checks, and output
********************************************************************************
use `base', clear

label variable date  "Calendar date"
label variable state "State abbreviation"
label variable mode  "Fishing mode"

foreach sp of local specs {
    label variable open_`sp'       "Open-season indicator: `sp'"
    label variable min_`sp'        "Minimum size in inches: `sp'"
    label variable max_`sp'        "Maximum size in inches, if applicable: `sp'"
    label variable bag_`sp'        "Daily possession limit in fish: `sp'"
    label variable missingdoc_`sp' "PDF lacks a rule for species-state-year-mode: `sp'"
    label variable needsreview_`sp' "Complex/spatial rule requiring review: `sp'"
    label variable imprecise_`sp'  "Source period is not precisely dated: `sp'"
    label variable note_`sp'       "Source note: `sp'"
}

isid date state mode
assert inrange(year, 2010, 2025)
assert inlist(mode, "private", "for_hire")

compress
sort date state mode


* add some manual checks and validations
gen byte unlimited_bag_pollock = open_pollock == 1 & missingdoc_pollock == 0
gen byte unlimited_bag_redfish = open_redfish == 1 & missingdoc_redfish == 0
gen byte unlimited_bag_littletunny = open_littletunny == 1 & missingdoc_littletunny == 0




replace mode="pr" if mode=="private"
replace mode="fh" if mode=="for_hire"
gen state_mode=state+"_"+mode
encode state_mode, gen(state_mode2)
xtset state_mode2 date

*drop needs* imprecise* note*  missingdoc*

reshape long min_ max_ bag_ open_ unlimited_bag_ needs_ imprecise_ note_  missingdoc_, i(state mode state_mode state_mode2 date) j(prim1_common) string

replace prim1_common="acadianredfish" if prim1_common=="redfish"

order state mode state_mode state_mode2 prim1_common date year
ds state mode state_mode state_mode2 prim1_common date year, not
renvarlab `r(varlist)', postdrop(1)


*merge m:1 state mode year prim1_common using "$output_dir/zero_dtrip_strata.dta"
*drop if _merge==3

preserve
keep if missing(open)
contract state mode year prim1_common
sort prim1_common state mode year
list, sepby(prim1_common state mode)
restore

* add regulations for species-mode-year combinations in which there were no documented regs. 
* covers:
	*ME/NH-all modes-tautog/scup/summerflounder- all years
	*ME/NH-all modes-bsb-[2010,2013]
* will assume the regs follow the MA regs. 
* many of these options will drop out of the choice set later, when I remove state-mode-species-year combinations with zero trips
* first drop existing cells, then duplicate the MA regs
gen byte reg_imputed_ma=0

drop if inlist(state, "ME", "NH") & inlist(prim1_common, "tautog", "scup", "summerflounder")
expand 2 if state=="MA" & inlist(prim1_common, "tautog", "scup", "summerflounder"), gen(dup)
replace state="ME" if dup==1
replace reg_imputed_ma=1 if dup==1
drop dup

expand 2 if state=="MA" & inlist(prim1_common, "tautog", "scup", "summerflounder"), gen(dup)
replace state="NH" if dup==1
replace reg_imputed_ma=1 if dup==1
drop dup 

drop if inlist(state, "ME", "NH") & inlist(prim1_common, "blackseabass") & inrange(year, 2010,2013)
expand 2 if state=="MA" & inlist(prim1_common, "blackseabass") & inrange(year, 2010,2013), gen(dup)
replace state="ME" if dup==1
replace reg_imputed_ma=1 if dup==1
drop dup 

expand 2 if state=="MA" & inlist(prim1_common, "blackseabass") & inrange(year, 2010,2013), gen(dup)
replace state="NH" if dup==1
replace reg_imputed_ma=1 if dup==1
drop dup 

preserve
keep if missing(open)

count
if `r(N)'>0{
contract state mode year prim1_common
sort prim1_common state mode year
list, sepby(prim1_common state mode)
}
restore

rename prim1_common alt_name
rename mode reg_mode
keep state date reg_mode alt_name open
keep if inlist(reg_mode, "pr", "fh")


rename reg_mode mode1
isid state date mode1 alt_name


keep if (inlist(alt_name, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(alt_name, "blueshark", "haddock",  "pollock", "scup") | ///
                    inlist(alt_name, "stripedbass", "summerflounder", "tautog", "winterflounder" ) | ///
					inlist(alt_name, "silverhake", "cusk", "acadianredfish", "shortfinmako", "redpolshakecusk") ) 
					
					
*bysort state date mode: assert _N==18

save "$output_dir/daily_rec_regulations_2010_2025_mode.dta", replace
