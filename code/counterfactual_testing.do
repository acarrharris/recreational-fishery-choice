/*******************************************************************************
* 2026 COUNTERFACTUAL: ATLANTIC COD OPEN IN MAY
*
* Purpose:
*   Predict 2026 targeting behavior under:
*
*   (1) Baseline:
*       2025 choice occasions and 2025 regulations carried forward to 2026.
*
*   (2) Cod May open:
*       Same as baseline, except Atlantic cod is open during May using the
*       same bag and minimum-size limits used when cod was open in 2025.
*
* Model:
*   Full model estimated using 2010-2025 data.
*
* Required files:
*   $output_dir\mnl_final_full.ster
*   $output_dir\choice_data_master15.dta
*   $input_dir\daily_rec_regulations_2010_2025.dta
*******************************************************************************/

clear all
set more off

*===============================================================================
* 0. SETTINGS
*===============================================================================

* MODIFY THESE PATHS IF THIS FILE IS RUN SEPARATELY FROM THE MAIN MODEL SCRIPT.

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

local forecast_year 2026
local source_year   2025

local model_file ///
    "$output_dir\mnl_full_2010_2025.ster"

local choice_file ///
    "$output_dir\choice_data_master15.dta"

local regulation_file ///
    "$input_dir\daily_rec_regulations_2010_2025.dta"


*===============================================================================
* 1. LOAD SAVED FULL-SAMPLE MODEL AND IDENTIFY REQUIRED VARIABLES
*===============================================================================

estimates use "`model_file'"
estimates store full_model

* Extract coefficient names from saved model.
matrix b=e(b)
local coefnames : colnames b

*===============================================================================
* IDENTIFY VARIABLES REQUIRED BY SAVED MODEL
*===============================================================================

local open_species_month_vars ""
local altstate_vars ""
local altmode_vars ""
local altmonth_vars ""

foreach v of local coefnames {

    * Species x month x open.
    if substr("`v'",1,5)=="open_" & strpos("`v'","_mnth") {
        local open_species_month_vars "`open_species_month_vars' `v'"
    }

    * Species x state.
    if substr("`v'",1,4)=="ast_" & strpos("`v'","_state") {
        local altstate_vars "`altstate_vars' `v'"
    }

    * Species x mode.
    if substr("`v'",1,3)=="ad_" & strpos("`v'","_mode") {
        local altmode_vars "`altmode_vars' `v'"
    }

    * Species x month.
    if substr("`v'",1,3)=="am_" & strpos("`v'","_mnth") {
        local altmonth_vars "`altmonth_vars' `v'"
    }
}

di as text _newline "Species x month x open:"
di as result "`open_species_month_vars'"

di as text _newline "Species x state:"
di as result "`altstate_vars'"

di as text _newline "Species x mode:"
di as result "`altmode_vars'"

di as text _newline "Species x month:"
di as result "`altmonth_vars'"


* Confirm May Atlantic cod effect exists.
local cod_may_var "open_atlanticcod_mnth5"
local has_cod_may : list cod_may_var in open_species_month_vars

if !`has_cod_may' {
    di as error "ERROR: Saved model does not contain `cod_may_var'."
    exit 498
}

di as text _newline "Variables/coefficients in saved model:"
di as result "`coefnames'"




*===============================================================================
* 2. CREATE 2026 BASELINE REGULATIONS
*
* Baseline assumes the 2025 regulatory calendar repeats in 2026.
*===============================================================================

use "`regulation_file'", clear

capture drop state_mode state_mode2

rename prim1_common alt_name

keep if year==`source_year'

* Convert mode to coding used in choice data.
gen byte mode_numeric=1 if mode=="fh"
replace mode_numeric=2 if mode=="pr"

assert !missing(mode_numeric)

drop mode
rename mode_numeric mode

* Save original month/day.
gen byte cal_month=month(date)
gen byte cal_day=day(date)

* Shift calendar from 2025 to 2026.
drop date

gen double date=mdy(cal_month,cal_day,`forecast_year')
format date %td

assert !missing(date)

keep state mode date cal_month cal_day alt_name open bag min

isid state mode date alt_name

tempfile regs_2026_baseline
save `regs_2026_baseline', replace


*===============================================================================
* 3. IDENTIFY 2025 OPEN-SEASON ATLANTIC COD BAG/SIZE LIMITS
*===============================================================================

use "`regulation_file'", clear

keep if year==`source_year' & ///
        prim1_common=="atlanticcod" & ///
        open==1

assert _N>0

* Inspect regulations before proceeding.
di as text _newline ///
    "Atlantic cod regulations during open portions of 2025:"

tab bag, missing
tab min, missing

assert !missing(bag)
assert !missing(min)


*-------------------------------------------------------------------------------
* Identify unique regulation by state x mode.
*-------------------------------------------------------------------------------

egen byte regtag=tag(state mode bag min)

bysort state mode: egen byte n_open_regs=total(regtag)

list state mode bag min if regtag, sepby(state mode)

quietly summarize n_open_regs

if r(max)>1 {

    di as error _newline ///
        "ERROR: Multiple Atlantic cod bag/minimum-size combinations occur"

    di as error ///
        "within at least one state x mode during the 2025 open season."

    di as error ///
        "Review the regulations before constructing the counterfactual."

    exit 498
}

keep if regtag

keep state mode bag min

rename bag cod_open_bag
rename min cod_open_min


* Convert mode to choice-data coding.
gen byte mode_numeric=1 if mode=="fh"
replace mode_numeric=2 if mode=="pr"

assert !missing(mode_numeric)

drop mode
rename mode_numeric mode

isid state mode

tempfile cod_2025_open_limits
save `cod_2025_open_limits', replace


*===============================================================================
* 4. CREATE COUNTERFACTUAL 2026 REGULATIONS
*===============================================================================

use `regs_2026_baseline', clear

merge m:1 state mode using `cod_2025_open_limits'

assert inlist(_merge,1,3)
drop _merge


*-------------------------------------------------------------------------------
* Open Atlantic cod during May.
*-------------------------------------------------------------------------------

replace open=1 if ///
    alt_name=="atlanticcod" & ///
    cal_month==5

replace bag=cod_open_bag if ///
    alt_name=="atlanticcod" & ///
    cal_month==5

replace min=cod_open_min if ///
    alt_name=="atlanticcod" & ///
    cal_month==5


* Verify counterfactual.
assert open==1 if ///
    alt_name=="atlanticcod" & ///
    cal_month==5

assert !missing(bag,min) if ///
    alt_name=="atlanticcod" & ///
    cal_month==5


drop cod_open_bag cod_open_min

isid state mode date alt_name

tempfile regs_2026_codmay
save `regs_2026_codmay', replace


*===============================================================================
* 5. CREATE FROZEN 2026 CHOICE OCCASIONS
*
* Use 2025 anglers/trips/covariates, but assign them to the same calendar
* month/day in 2026.
*===============================================================================

use "`choice_file'", clear

keep if year==`source_year'

assert _N>0

* Verify choice-set structure.
bysort group: assert _N==15

bysort group: egen byte nchoice_check=total(choice)
assert nchoice_check==1
drop nchoice_check


*-------------------------------------------------------------------------------
* Shift dates to 2026.
*-------------------------------------------------------------------------------

rename date source_date
format source_date %td

gen double date=mdy(cal_month,cal_day,`forecast_year')
format date %td

assert !missing(date)

tempfile frozen_2026
save `frozen_2026', replace


*===============================================================================
* 6. GENERATE PREDICTIONS UNDER EACH SCENARIO
*===============================================================================

tempfile all_predictions

local first=1

foreach scenario in baseline cod_may_open {
    di as text _newline ///
        "=============================================================="

    di as text ///
        "2026 prediction scenario: `scenario'"

    di as text ///
        "=============================================================="


    *---------------------------------------------------------------------------
    * Start with identical frozen 2025 choice occasions.
    *---------------------------------------------------------------------------

    use `frozen_2026', clear


    *---------------------------------------------------------------------------
    * Replace regulations.
    *---------------------------------------------------------------------------

    capture drop open bag min

	if "`scenario'"=="baseline" {

		merge m:1 state mode date alt_name ///
			using `regs_2026_baseline', ///
			keep(master match)
	}

	else if "`scenario'"=="cod_may_open" {

		merge m:1 state mode date alt_name ///
			using `regs_2026_codmay', ///
			keep(master match)
	}

	* Every choice-data observation must match a regulation.
	assert _merge==3

	drop _merge

	assert !missing(open)


		  *===========================================================================
		* RECREATE ALL INTERACTIONS REQUIRED BY SAVED MODEL
		*===========================================================================


		*---------------------------------------------------------------------------
		* A. Species x month x open
		*
		* Example:
		*     open_atlanticcod_mnth5
		*---------------------------------------------------------------------------

		foreach v of local open_species_month_vars {

			local temp = subinstr("`v'","open_","",1)
			local pos  = strpos("`temp'","_mnth")

			local s = substr("`temp'",1,`pos'-1)
			local m = real(substr("`temp'",`pos'+5,.))

			capture drop `v'

			gen byte `v' = ///
				alt_name=="`s'" & ///
				cal_month==`m' & ///
				open==1
		}


		*---------------------------------------------------------------------------
		* B. Species x state
		*
		* Example:
		*     ast_acadianredfish_state1
		*
		* IMPORTANT:
		*     state1/state2/state3 refer to state_id, NOT the raw string variable
		*     state ("ME", "NH", "MA").
		*---------------------------------------------------------------------------

		foreach v of local altstate_vars {

			local temp = subinstr("`v'","ast_","",1)
			local pos  = strpos("`temp'","_state")

			local s  = substr("`temp'",1,`pos'-1)
			local st = real(substr("`temp'",`pos'+6,.))

			capture drop `v'

			gen byte `v' = ///
				alt_name=="`s'" & ///
				state_id==`st'
		}


		*---------------------------------------------------------------------------
		* C. Species x mode
		*
		* Example:
		*     ad_atlanticcod_mode2
		*
		* mode1/mode2 refer to mode_id.
		*---------------------------------------------------------------------------

		foreach v of local altmode_vars {

			local temp = subinstr("`v'","ad_","",1)
			local pos  = strpos("`temp'","_mode")

			local s = substr("`temp'",1,`pos'-1)
			local md = real(substr("`temp'",`pos'+5,.))

			capture drop `v'

			gen byte `v' = ///
				alt_name=="`s'" & ///
				mode_id==`md'
		}


		*---------------------------------------------------------------------------
		* D. Species x month
		*
		* Example:
		*     am_atlanticcod_mnth5
		*---------------------------------------------------------------------------

		foreach v of local altmonth_vars {

			local temp = subinstr("`v'","am_","",1)
			local pos  = strpos("`temp'","_mnth")

			local s = substr("`temp'",1,`pos'-1)
			local m = real(substr("`temp'",`pos'+5,.))

			capture drop `v'

			gen byte `v' = ///
				alt_name=="`s'" & ///
				cal_month==`m'
		}
			*===========================================================================
    * SCENARIO CHECKS
    *===========================================================================

    di as text _newline ///
        "Atlantic cod May opening status:"

    tab `cod_may_var' ///
        if alt_name=="atlanticcod" & cal_month==5


    if "`scenario'"=="baseline" {

        assert `cod_may_var'==0 ///
            if alt_name=="atlanticcod" & ///
               cal_month==5
    }

    else if "`scenario'"=="cod_may_open" {

        assert `cod_may_var'==1 ///
            if alt_name=="atlanticcod" & ///
               cal_month==5
    }


	*===========================================================================
* VERIFY ALL VARIABLES NEEDED FOR PREDICTION
*===========================================================================

		local prediction_vars ///
			`open_species_month_vars' ///
			`altstate_vars' ///
			`altmode_vars' ///
			`altmonth_vars' ///
			sqrt_catch_avail_14d ///
			predicted_cost100 ///
			group alt psu_id wp_int

		local missing_vars ""

		foreach v of local prediction_vars {

			capture confirm variable `v'

			if _rc {
				local missing_vars "`missing_vars' `v'"
			}
		}

		if "`missing_vars'"!="" {

			di as error _newline ///
				"ERROR: Variables required for prediction are missing:"

			di as error "`missing_vars'"

			exit 111
		}

		di as result ///
			"All variables required for prediction are present."
    *===========================================================================
    * PREDICT USING SAVED 2010-2025 MODEL
    *===========================================================================

    estimates restore full_model

    predict double phat, pr


    *---------------------------------------------------------------------------
    * Verify probabilities.
    *---------------------------------------------------------------------------

    assert !missing(phat)

    bysort group: egen double psum=total(phat)

    assert abs(psum-1)<1e-6

    drop psum


    *---------------------------------------------------------------------------
    * Convert probabilities to predicted trips.
    *---------------------------------------------------------------------------

    assert !missing(wp_int)

    gen double predicted_trips=wp_int*phat

    gen str20 scenario="`scenario'"

    gen int forecast_year=`forecast_year'


    *---------------------------------------------------------------------------
    * Save alternative-level predictions.
    *---------------------------------------------------------------------------

    keep forecast_year scenario ///
        group cal_month state mode ///
        alt alt_name wp_int ///
        phat predicted_trips

    if `first' {

        save `all_predictions', replace
        local first=0
    }

    else {

        append using `all_predictions'
        save `all_predictions', replace
    }
}


*===============================================================================
* 7. SAVE CHOICE-OCCASION-LEVEL PREDICTIONS
*===============================================================================

use `all_predictions', clear

sort scenario group alt

compress

save ///
    "$output_dir\counterfactual_2026_cod_may_predictions.dta", ///
    replace


*===============================================================================
* 8. MONTHLY SPECIES-LEVEL RESULTS
*===============================================================================

collapse (sum) predicted_trips, ///
    by(forecast_year scenario cal_month alt_name)


*-------------------------------------------------------------------------------
* Calculate predicted shares.
*-------------------------------------------------------------------------------

bysort scenario cal_month: ///
    egen double total_predicted_trips=total(predicted_trips)

gen double predicted_share = ///
    predicted_trips/total_predicted_trips

drop total_predicted_trips


*-------------------------------------------------------------------------------
* Put baseline and counterfactual side-by-side.
*-------------------------------------------------------------------------------

reshape wide predicted_trips predicted_share, ///
    i(forecast_year cal_month alt_name) ///
    j(scenario) string


*-------------------------------------------------------------------------------
* Counterfactual changes.
*-------------------------------------------------------------------------------

gen double delta_trips = ///
    predicted_tripscod_may_open - ///
    predicted_tripsbaseline

gen double delta_share = ///
    predicted_sharecod_may_open - ///
    predicted_sharebaseline

gen double delta_share_pp=100*delta_share


label variable predicted_tripsbaseline ///
    "Baseline predicted trips"

label variable predicted_tripscod_may_open ///
    "Cod-May-open predicted trips"

label variable delta_trips ///
    "Change in predicted trips"

label variable predicted_sharebaseline ///
    "Baseline predicted share"

label variable predicted_sharecod_may_open ///
    "Cod-May-open predicted share"

label variable delta_share_pp ///
    "Change in predicted share (percentage points)"


format predicted_trips* delta_trips %15.0fc
format predicted_share* %9.4f
format delta_share_pp %9.3f

sort cal_month alt_name


save ///
    "$output_dir\counterfactual_2026_cod_may_monthly.dta", ///
    replace


*===============================================================================
* 9. DISPLAY MAY SUBSTITUTION EFFECTS
*===============================================================================

di as text _newline ///
    "=============================================================="

di as text ///
    "MAY 2026 COUNTERFACTUAL EFFECTS"

di as text ///
    "=============================================================="


list alt_name ///
    predicted_tripsbaseline ///
    predicted_tripscod_may_open ///
    delta_trips ///
    predicted_sharebaseline ///
    predicted_sharecod_may_open ///
    delta_share_pp ///
    if cal_month==5, ///
    noobs clean


*===============================================================================
* 10. CHECK THAT TOTAL MAY TRIPS ARE UNCHANGED
*
* Since choice occasions and weights are fixed, changes should represent
* substitution among alternatives rather than changes in participation.
*===============================================================================

quietly summarize delta_trips if cal_month==5

egen double total_delta_may= ///
    total(delta_trips*(cal_month==5))

assert abs(total_delta_may)<1

drop total_delta_may


*===============================================================================
* 11. ANNUAL SPECIES-LEVEL EFFECTS
*===============================================================================

use `all_predictions', clear

collapse (sum) predicted_trips, ///
    by(forecast_year scenario alt_name)

bysort scenario: ///
    egen double total_predicted_trips=total(predicted_trips)

gen double predicted_share = ///
    predicted_trips/total_predicted_trips

drop total_predicted_trips


reshape wide predicted_trips predicted_share, ///
    i(forecast_year alt_name) ///
    j(scenario) string


gen double delta_trips = ///
    predicted_tripscod_may_open - ///
    predicted_tripsbaseline

gen double delta_share = ///
    predicted_sharecod_may_open - ///
    predicted_sharebaseline

gen double delta_share_pp=100*delta_share


format predicted_trips* delta_trips %15.0fc
format predicted_share* %9.4f
format delta_share_pp %9.3f


gsort -delta_trips


di as text _newline ///
    "=============================================================="

di as text ///
    "ANNUAL 2026 COUNTERFACTUAL EFFECTS"

di as text ///
    "=============================================================="


list alt_name ///
    predicted_tripsbaseline ///
    predicted_tripscod_may_open ///
    delta_trips ///
    predicted_sharebaseline ///
    predicted_sharecod_may_open ///
    delta_share_pp, ///
    noobs clean


*save  "$output_dir\counterfactual_2026_cod_may_annual.dta",  replace


di as result _newline ///
    "2026 Atlantic cod May counterfactual completed successfully."