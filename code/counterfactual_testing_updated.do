/*******************************************************************************
* 2026 COUNTERFACTUAL: COD RETENTION OPEN IN MAY
* Full-sample 2010-2025 MNL; source-year covariates/weights held fixed.
* Baseline repeats source-year open status on the same calendar month/day.
* Counterfactual opens cod in May; all opening regressors are rebuilt.
* Bag/minimum-size limits are not regressors in this model. This script changes
* retention-open status only; it does not estimate separate bag/size effects.
*
* Required: mnl_full_2010_2025.ster and mnl_full_2010_2025_data.dta, saved together
* by the full-sample estimation block. Do not substitute rolling-window data.
*******************************************************************************/
version 19
clear all
set more off

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
local forecast_year=2026
local source_year=2025
local scenario_month=10
local model_file "$output_dir\mnl_full_2010_2025.ster"
local choice_file "$output_dir\mnl_full_2010_2025_data.dta"
local regulation_file "$input_dir\daily_rec_regulations_2010_2025.dta"
local output_stub "$output_dir\counterfactual_`forecast_year'_cod_may"
local output_stub "$output_dir\counterfactual_`forecast_year'_hadd_oct_closed"

*===============================================================================
* 1. LOAD THE EXACT FULL-SAMPLE MODEL AND PREPARED ESTIMATION DATA
*===============================================================================
confirm file "`model_file'"
confirm file "`choice_file'"
estimates use "`model_file'"
if "`e(cmd)'"!="asclogit" {
    di as error "This counterfactual script requires the saved asclogit MNL model."
    exit 498
}
assert e(converged)==1
estimates store full_model
matrix fitted_b=e(b)
local coefficient_names : colnames fitted_b

use "`choice_file'", clear
confirm variable full_estimation_sample open_pool

* Use the exact generated-variable definitions saved during full-sample fitting,
* including columns subsequently omitted by Stata. This preserves pool membership.
local species_open_vars
capture ds osp_*
if _rc==0 local species_open_vars `r(varlist)'
local month_open_vars
capture ds omdev_*
if _rc==0 local month_open_vars `r(varlist)'
local direct_species
foreach v of local species_open_vars {
    local sp=substr("`v'", 5, .)
    local direct_species `direct_species' `sp'
}
di as text "Direct species opening variables: `species_open_vars'"
di as text "Cod/haddock monthly opening deviations: `month_open_vars'"

* Identify which variables the fitted coefficients require. Strip omitted/base
* markers; alternative constants (_cons) are supplied by asclogit itself.
* The current model uses generated regressors, not factor-variable interactions.
local required_vars
foreach raw of local coefficient_names {
    local v=subinstr("`raw'", "o.", "", .)
    local v=subinstr("`v'", "b.", "", .)
    if "`v'"=="_cons" continue
    capture confirm numeric variable `v'
    if _rc {
        di as error "Required fitted variable missing from prepared data: `raw'"
        di as error "Use the prepared dataset saved with these exact full-sample estimates."
        exit 111
    }
    local required_vars `required_vars' `v'
}
local required_vars : list uniq required_vars

* Check that saved opening columns really partition the original open status.
egen double original_open_partition=rowtotal(open_pool `species_open_vars')
assert original_open_partition==open
drop original_open_partition

* Freeze only source-year cases that were eligible in the full-sample fit.
keep if year==`source_year' & full_estimation_sample==1
assert _N>0
isid group alt
bysort group: assert _N==15
bysort group: egen byte nchoice_check=total(choice)
assert nchoice_check==1
drop nchoice_check
assert !missing(wp_int) & wp_int>0
bysort group: assert wp_int==wp_int[1]
assert cal_month==month(date) & cal_day==day(date)
rename date source_date
clonevar source_open=open
gen double date=mdy(cal_month, cal_day, `forecast_year')
format source_date date %td
quietly count if missing(date)
di as text "Rows without a corresponding forecast-year calendar date: " r(N)
drop if missing(date)
replace year=`forecast_year'
assert _N>0
egen byte case_tag=tag(group)
quietly summarize wp_int if case_tag, meanonly
local frozen_trip_total=r(sum)
drop case_tag
tempfile frozen_cases
save `frozen_cases', replace

*===============================================================================
* 2. BASELINE REGULATORY CALENDAR: REPEAT SOURCE-YEAR OPEN STATUS
*===============================================================================
use "`regulation_file'", clear
rename prim1_common alt_name
keep if year(date)==`source_year' & inlist(mode, "fh", "pr")
keep state mode date alt_name open
gen byte mode_numeric=cond(mode=="fh", 1, 2)
drop mode
rename mode_numeric mode
gen double forecast_date=mdy(month(date), day(date), `forecast_year')
drop if missing(forecast_date)
drop date
rename forecast_date date
format date %td
assert inlist(open, 0, 1)
isid state mode date alt_name
tempfile baseline_regs
save `baseline_regs', replace

*===============================================================================
* 3. PREDICT BASELINE AND COD-MAY-OPEN SCENARIOS
*===============================================================================
tempfile all_predictions
local first=1
*foreach scenario in baseline cod_may_open {
foreach scenario in baseline hadd_oct_closed {

    use `frozen_cases', clear
    drop open
    merge m:1 state mode date alt_name using `baseline_regs', keep(master match) generate(reg_match)
    assert reg_match==3
    drop reg_match
    assert open==source_open
/*
    if "`scenario'"=="cod_may_open" {
        replace open=1 if alt_name=="atlanticcod" & cal_month==`scenario_month'
        assert open==1 if alt_name=="atlanticcod" & cal_month==`scenario_month'
    }
	assert open==source_open if !(alt_name=="atlanticcod" & cal_month==`scenario_month')

	*/
 if "`scenario'"=="hadd_oct_closed" {
        replace open=0 if alt_name=="haddock" & cal_month==`scenario_month'
        assert open==0 if alt_name=="haddock" & cal_month==`scenario_month'
    }
    assert open==source_open if !(alt_name=="haddock" & cal_month==`scenario_month')
    quietly count if open!=source_open
    di as text "`scenario': alternative rows with changed opening status = " r(N)

    * Rebuild direct annual opening slopes.
    foreach v of local species_open_vars {
        local sp=substr("`v'", 5, .)
        replace `v'=(alt_name=="`sp'" & open==1)
    }

    * Pooled species are precisely those without a direct annual opening column.
    replace open_pool=open
    foreach sp of local direct_species {
        replace open_pool=0 if alt_name=="`sp'"
    }
    egen double open_partition=rowtotal(open_pool `species_open_vars')
    assert open_partition==open
    drop open_partition

    * Rebuild supported monthly deviations. No separate May coefficient is
    * required: without one, cod inherits its direct or pooled base opening slope.
    foreach v of local month_open_vars {
        if !regexm("`v'", "^omdev_(atlanticcod|haddock)_m([0-9]+)$") {
            di as error "Unexpected monthly opening variable name: `v'"
            exit 498
        }
        local sp=regexs(1)
        local mm=real(regexs(2))
        replace `v'=(alt_name=="`sp'" & cal_month==`mm' & open==1)
    }

    * Ordinary species-state/mode/month controls, costs, catch, and any included
    * experience remain as saved in the source-year prepared estimation data.
    foreach v of local required_vars {
        assert !missing(`v')
    }
    estimates restore full_model
    predict double phat, pr
    assert !missing(phat)
    assert inrange(phat, 0, 1)
    bysort group: egen double psum=total(phat)
    assert abs(psum-1)<1e-6
    drop psum
    gen double predicted_trips=wp_int*phat
    gen str20 scenario="`scenario'"
    gen int forecast_year=`forecast_year'
    gen int source_year=`source_year'
    keep forecast_year source_year scenario group source_date date cal_month state mode ///
        alt alt_name wp_int open source_open phat predicted_trips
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
* 4. SAVE CASE-LEVEL PROBABILITIES AND CHECK SCENARIO INVARIANTS
*===============================================================================
use `all_predictions', clear
sort scenario group alt
compress
save "`output_stub'_predictions.dta", replace
preserve
keep group alt cal_month scenario phat
reshape wide phat, i(group alt cal_month) j(scenario) string
*assert abs(phatcod_may_open-phatbaseline)<1e-10 if cal_month!=`scenario_month'
assert abs(phathadd_oct_closed-phatbaseline)<1e-10 if cal_month!=`scenario_month'
restore

*===============================================================================
* 5. MONTHLY SPECIES RESULTS: SHARES WITHIN EACH MONTH
*===============================================================================
collapse (sum) predicted_trips, by(forecast_year source_year scenario cal_month alt_name)
bysort forecast_year scenario cal_month: egen double total_predicted_trips=total(predicted_trips)
assert total_predicted_trips>0
gen double predicted_share=predicted_trips/total_predicted_trips
drop total_predicted_trips
reshape wide predicted_trips predicted_share, i(forecast_year source_year cal_month alt_name) j(scenario) string
gen double delta_trips=predicted_tripshadd_oct_closed-predicted_tripsbaseline
gen double delta_share=predicted_sharehadd_oct_closed-predicted_sharebaseline
gen double delta_share_pp=100*delta_share
gen double pct_delta_trips=100*delta_trips/predicted_tripsbaseline if predicted_tripsbaseline>0
bysort forecast_year cal_month: egen double total_delta=total(delta_trips)
bysort forecast_year cal_month: egen double base_total=total(predicted_tripsbaseline)
assert abs(total_delta)<1e-8*max(1, base_total)
assert abs(delta_trips)<1e-8*max(1, base_total) if cal_month!=`scenario_month'
drop total_delta base_total
format predicted_trips* delta_trips %15.0fc
format predicted_share* %9.4f
format delta_share_pp pct_delta_trips %9.3f
label variable delta_share_pp "Change in share (percentage points)"
label variable delta_trips "Counterfactual minus baseline trips"
sort cal_month alt_name
*save "`output_stub'_monthly.dta", replace
*export delimited using "`output_stub'_monthly.csv", replace
*list alt_name predicted_tripsbaseline predicted_tripscod_may_open delta_trips ///
*    predicted_sharebaseline predicted_sharecod_may_open delta_share_pp if cal_month==`scenario_month', noobs clean

*===============================================================================
* 6. ANNUAL SPECIES RESULTS: SHARES OF ALL RETAINED ANNUAL TRIPS
*===============================================================================
use `all_predictions', clear
replace alt_name="cod_haddock" if inlist(alt_name, "haddock", "atlanticcod")
collapse (sum) predicted_trips, by(forecast_year source_year scenario alt_name cal_month)

bysort forecast_year scenario cal_month: egen double total_predicted_trips=total(predicted_trips)
gen double predicted_share=predicted_trips/total_predicted_trips
drop total_predicted_trips
reshape wide predicted_trips predicted_share, i(forecast_year source_year alt_name cal_month) j(scenario) string
gen double delta_trips=predicted_tripshadd_oct_closed-predicted_tripsbaseline
gen double delta_share=predicted_sharehadd_oct_closed-predicted_sharebaseline
gen double delta_share_pp=100*delta_share
gen double pct_delta_trips=100*delta_trips/predicted_tripsbaseline if predicted_tripsbaseline>0
egen double total_delta=total(delta_trips)
drop total_delta
format predicted_trips* delta_trips %15.0fc
format predicted_share* %9.4f
format delta_share_pp pct_delta_trips %9.3f
gsort -delta_trips
*save "`output_stub'_annual.dta", replace
*export delimited using "`output_stub'_annual.csv", replace
browse alt_name predicted_tripsbaseline predicted_tripshadd_oct_closed delta_trips cal_month ///
    predicted_sharebaseline predicted_sharehadd_oct_closed delta_share_pp if cal_month==10 
	, noobs clean

di as result "Cod-May-open counterfactual completed. Total trips held at `frozen_trip_total'."
