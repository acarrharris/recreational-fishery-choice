version 17
clear all
set more off

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

set seed 03211990
capture mkdir "$output_dir\validation_models"

*===============================================================================
* PROGRAM: SCREEN SPECIES x MONTH OPENING EFFECTS IN THE TRAINING SAMPLE
*===============================================================================

capture program drop screen_species_month_open
program define screen_species_month_open, rclass
    version 17
    syntax, SPECIES(varname) MONTH(varname numeric) OPEN(varname numeric) ///
        [MINREGS(integer 2) MINCASES(integer 50) MINCHOICES(integer 3) MINNONCHOICES(integer 5)]

    confirm string variable `species'

    local open_vars
    local open_species_list
    local open_month_list

    * A regulatory record is unique by species, month, state, mode, date, and status.
    * This prevents repeated trip alternatives from inflating regulatory support.
    tempvar regulatory_record
    egen byte `regulatory_record'=tag(`species' `month' state mode date `open') if !missing(`open')

    levelsof `species' if !missing(`open'), local(species_values)

    foreach s of local species_values {
        levelsof `month' if `species'=="`s'" & !missing(`open'), local(month_values)

        foreach m of local month_values {
            quietly count if `species'=="`s'" & `month'==`m' & `open'==1 & `regulatory_record'==1
            local n_open_regs=r(N)
            quietly count if `species'=="`s'" & `month'==`m' & `open'==0 & `regulatory_record'==1
            local n_closed_regs=r(N)

            quietly count if `species'=="`s'" & `month'==`m' & `open'==1
            local n_open_cases=r(N)
            quietly count if `species'=="`s'" & `month'==`m' & `open'==0
            local n_closed_cases=r(N)

            quietly count if `species'=="`s'" & `month'==`m' & `open'==1 & choice==1
            local n_open_choices=r(N)
            quietly count if `species'=="`s'" & `month'==`m' & `open'==0 & choice==1
            local n_closed_choices=r(N)

            local n_open_nonchoices=`n_open_cases'-`n_open_choices'
            local n_closed_nonchoices=`n_closed_cases'-`n_closed_choices'

            local supported=(`n_open_regs'>=`minregs' & `n_closed_regs'>=`minregs' & ///
                `n_open_cases'>=`mincases' & `n_closed_cases'>=`mincases' & ///
                `n_open_choices'>=`minchoices' & `n_closed_choices'>=`minchoices' & ///
                `n_open_nonchoices'>=`minnonchoices' & `n_closed_nonchoices'>=`minnonchoices')

            if `supported' {
                local newvar open_`s'_mnth`m'
                capture drop `newvar'
                gen byte `newvar'=(`species'=="`s'" & `month'==`m' & `open'==1)
                label variable `newvar' "`s': retention open in month `m'"

                local open_vars `open_vars' `newvar'
                local open_species_list `open_species_list' `s'
                local open_month_list `open_month_list' `m'

                di as result "INCLUDED: `newvar'; regulations open/closed=" ///
                    `n_open_regs' "/" `n_closed_regs' "; cases=" ///
                    `n_open_cases' "/" `n_closed_cases' "; choices=" ///
                    `n_open_choices' "/" `n_closed_choices'
            }
            else {
                di as text "Excluded: `s', month `m'; regulations open/closed=" ///
                    `n_open_regs' "/" `n_closed_regs' "; cases=" ///
                    `n_open_cases' "/" `n_closed_cases' "; choices=" ///
                    `n_open_choices' "/" `n_closed_choices'
            }
        }
    }

    return local varlist "`open_vars'"
    return local specieslist "`open_species_list'"
    return local monthlist "`open_month_list'"
end


* Screener
program define screen_alt_interactions, rclass

    version 17

    syntax, CELL(varname numeric) PREFIX(name) ///
        [MINCases(integer 50) MINChoices(integer 5) MINNonchoices(integer 5)]

    local interaction_vars
    local interaction_alts
    local interaction_cells
    local base_cells

    levelsof alt, local(alternatives)

    foreach a of local alternatives {

        levelsof `cell' if alt==`a', local(cells)

        local supported_cells

        *-----------------------------------------------------------------------
        * Determine which alternative-by-cell combinations have enough support
        *-----------------------------------------------------------------------

        foreach c of local cells {

            quietly count if alt==`a' & `cell'==`c'
            local n_cases=r(N)

            quietly count if alt==`a' & `cell'==`c' & choice==1
            local n_chosen=r(N)

            local n_nonchosen=`n_cases'-`n_chosen'

            if `n_cases'>=`mincases' & ///
               `n_chosen'>=`minchoices' & ///
               `n_nonchosen'>=`minnonchoices' {

                local supported_cells `supported_cells' `c'
            }
            else {
                di as text "`prefix': excluding alt=`a', `cell'=`c'; " ///
                    "cases=`n_cases', chosen=`n_chosen', " ///
                    "nonchosen=`n_nonchosen'"
            }
        }

        *-----------------------------------------------------------------------
        * Omit one supported cell per alternative as its reference
        *-----------------------------------------------------------------------

        local nsupported: word count `supported_cells'

        if `nsupported'>=2 {

            * Choose the supported cell with the most chosen observations
            local base_cell
            local base_nchosen=-1

            foreach c of local supported_cells {

                quietly count if alt==`a' & `cell'==`c' & choice==1

                if r(N)>`base_nchosen' {
                    local base_nchosen=r(N)
                    local base_cell=`c'
                }
            }

            local base_cells `base_cells' `a':`base_cell'

            di as result "`prefix': alt=`a' reference `cell'=`base_cell'; " ///
                "chosen observations=`base_nchosen'"

            foreach c of local supported_cells {

                if `c'!=`base_cell' {

                    local newvar `prefix'_a`a'_c`c'

                    gen byte `newvar'=(alt==`a' & `cell'==`c')

                    local interaction_vars  `interaction_vars' `newvar'
                    local interaction_alts  `interaction_alts' `a'
                    local interaction_cells `interaction_cells' `c'
                }
            }
        }
        else {
            di as text "`prefix': no interactions created for alt=`a'; " ///
                "fewer than two supported `cell' cells"
        }
    }

    return local varlist "`interaction_vars'"
    return local altlist "`interaction_alts'"
    return local celllist "`interaction_cells'"
    return local baselist "`base_cells'"
end


*===============================================================================
* A. BUILD FULL 15-ALTERNATIVE MASTER DATASET
*===============================================================================

* Regulations
use "$input_dir\daily_rec_regulations_2010_2025.dta", clear
capture drop state_mode state_mode2
rename prim1_common alt_name

isid state mode date alt_name
bysort state mode date: assert _N==15

/*
gen byte cal_month=month(date) 
keep   date bag min alt year cal open
duplicates drop  
sort alt year date open
*/
tempfile regs
save `regs', replace

* MRIP trips
use "$input_dir\trip_data.dta", clear
rename mode1 mode

gen byte in_sample=(inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
    inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
    inlist(prim1_common, "summerflounder", "tautog", "tuna", "winterflounder")) & ///
    inlist(mode, "pr", "fh") & area_s=="WGOM"

keep if in_sample
keep if inrange(year,2010,2025)

* Expand every observed trip to the complete 15-species choice set
joinby state mode date using `regs'

* Cost-model species coding
merge m:1 alt_name using "$output_dir\trip_cost_species_codes.dta", keep(master match)
assert _merge==3
drop _merge

* Choice occasion and alternative ID
egen long group=group(psu_id strat_id id_code state mode date year)
encode alt_name, gen(alt)

bysort group: assert _N==15
gen byte choice=prim1_common==alt_name
bysort group: egen byte n_choice=total(choice)
assert n_choice==1
drop n_choice

* Match trip-cost model coding
destring wave, replace
destring area_x, replace

gen byte mode_cost=1 if mode=="fh"
replace mode_cost=2 if mode=="pr"
drop mode
rename mode_cost mode

assert !missing(primary_target, mode, area_x, wave)

* Stable numeric identifiers for interaction screening
capture confirm numeric variable state
if _rc {
    encode state, gen(state_id)
}
else {
    clonevar state_id=state
}

clonevar mode_id=mode

assert !missing(state_id, mode_id)

* Predicted trip cost
estimates use "$output_dir\trip_cost_model.ster"
predict double predicted_cost, mu
gen double predicted_cost100=predicted_cost/100

* Catch availability
merge m:1 state date alt_name mode using "$output_dir\availability_state.dta", keep(master match) nogen

* Calendar variables
gen byte cal_month=month(date)
gen byte cal_day=day(date)

* Survey declaration and QC
svyset psu_id [pweight=wp_int], strata(strat_id) singleunit(certainty)
assert !missing(open, predicted_cost100)
bysort group alt: assert _N==1
bysort group: assert _N==15

compress

save "$output_dir\choice_data_master15.dta", replace

*===============================================================================
* B. MNL ROLLING-ORIGIN ESTIMATION AND VALIDATION: 2017-2025
*===============================================================================

clear

tempfile species_results monthly_results
save `species_results', emptyok replace
save `monthly_results', emptyok replace

tempname postfit postval

postfile `postfit' int(forecast_year training_end) str3 model byte converged ///
    double(ll k ncases aic bic) using "$output_dir\rolling_model_fit.dta", replace

postfile `postval' int(forecast_year training_end) str3 model ///
    double(logloss brier top1_accuracy mean_pchosen mae_share rmse_share tvd wape_trip) ///
    using "$output_dir\rolling_validation_overall.dta", replace

*forvalues forecast_year=2014/2025 {
local forecast_year 2024
    local cutoff=`forecast_year'-1

    di as text _newline "=============================================================="
    di as text "MNL: training through `cutoff' -> forecasting `forecast_year'"
    di as text "=============================================================="

    *===========================================================================
    * 1. SELECT AND CREATE SPECIES x MONTH OPENING EFFECTS USING TRAINING DATA
    *===========================================================================

    use "$output_dir\choice_data_master15.dta", clear
    keep if year<=`cutoff'

    screen_species_month_open, species(alt_name) month(cal_month) open(open) ///
        minregs(2) mincases(50) minchoices(3) minnonchoices(5)

    local open_species_month_vars `r(varlist)'
    local open_species_values `r(specieslist)'
    local open_month_values `r(monthlist)'

	* Alternative × calendar month
	screen_alt_interactions, cell(cal_month) prefix(am) ///
		mincases(50) minchoices(5) minnonchoices(5)

	local altmonth_vars  `r(varlist)'
	local altmonth_alts  `r(altlist)'
	local altmonth_cells `r(celllist)'
	local altmonth_bases `r(baselist)'

	di as result "Selected alternative-month controls:"
	di as result "`altmonth_vars'"

	* Alternative × state
	screen_alt_interactions, cell(state_id) prefix(ast) ///
		mincases(100) minchoices(10) minnonchoices(10)

	local altstate_vars  `r(varlist)'
	local altstate_alts  `r(altlist)'
	local altstate_cells `r(celllist)'
	local altstate_bases `r(baselist)'

	di as result "Selected alternative-state controls:"
	di as result "`altstate_vars'"

	* Alternative × mode
	screen_alt_interactions, cell(mode_id) prefix(ad) ///
		mincases(100) minchoices(10) minnonchoices(10)

	local altmode_vars  `r(varlist)'
	local altmode_alts  `r(altlist)'
	local altmode_cells `r(celllist)'
	local altmode_bases `r(baselist)'

	di as result "Selected alternative-mode controls:"
	di as result "`altmode_vars'"


	*===============================================================================
	* COD AND HADDOCK BAG- AND SIZE-LIMIT EFFECTS
	* Reference values are calculated from the training sample only.
	*===============================================================================

	local limit_vars

foreach s in atlanticcod haddock {

    * Confirm that limits are observed whenever retention is open
    quietly count if alt_name=="`s'" & open==1 & missing(bag)
    if r(N)>0 {
        di as error "`s': " r(N) " open observations have missing bag limits"
    }

    quietly count if alt_name=="`s'" & open==1 & missing(min)
    if r(N)>0 {
        di as error "`s': " r(N) " open observations have missing size limits"
    }

    * Training-period reference values
    quietly summarize bag if alt_name=="`s'" & open==1, meanonly
    local mean_bag_`s'=r(mean)
    local min_bag_`s'=r(min)
    local max_bag_`s'=r(max)
    local n_bag_`s'=r(N)

    quietly summarize min if alt_name=="`s'" & open==1, meanonly
    local mean_size_`s'=r(mean)
    local min_`s'=r(min)
    local max_size_`s'=r(max)
    local n_size_`s'=r(N)

    * Count distinct regulations among open observations
    quietly levelsof bag if alt_name=="`s'" & open==1, local(bag_values_`s')
    local n_bag_values_`s': word count `bag_values_`s''

    quietly levelsof min if alt_name=="`s'" & open==1, local(size_values_`s')
    local n_size_values_`s': word count `size_values_`s''

    * Bag effect: one-unit increase relative to the training-sample mean
    if `n_bag_`s''>0 & `n_bag_values_`s''>=2 {
        gen double bag_`s'=cond(alt_name=="`s'" & open==1, ///
            bag-`mean_bag_`s'', 0)

        label variable bag_`s' ///
            "`s': open bag limit minus training-period mean"

        local limit_vars `limit_vars' bag_`s'

        di as result "`s' bag effect included: mean=" ///
            %9.3f `mean_bag_`s'' ", range=" ///
            %9.3f `min_bag_`s'' " to " %9.3f `max_bag_`s'' ///
            ", distinct values=" `n_bag_values_`s''
    }
    else {
        di as text "`s' bag effect excluded: fewer than two distinct open bag limits"
    }

    * Size effect: one-unit increase relative to the training-sample mean
    if `n_size_`s''>0 & `n_size_values_`s''>=2 {
        gen double size_`s'=cond(alt_name=="`s'" & open==1, ///
            min-`mean_size_`s'', 0)

        label variable size_`s' ///
            "`s': open minimum size minus training-period mean"

        local limit_vars `limit_vars' size_`s'

        di as result "`s' size effect included: mean=" ///
            %9.3f `mean_size_`s'' ", range=" ///
            %9.3f `min_size_`s'' " to " %9.3f `max_size_`s'' ///
            ", distinct values=" `n_size_values_`s''
    }
    else {
        di as text "`s' size effect excluded: fewer than two distinct open size limits"
    }
}


    local n_open_terms: word count `open_species_month_vars'
    di as result "Selected `n_open_terms' species-month opening effects:"
    di as result "`open_species_month_vars'"

    * Save term metadata so the stored model can be used in later sessions.
    preserve
        clear
        set obs `n_open_terms'
        gen str32 variable_name=""
        gen str24 alt_name=""
        gen byte cal_month=.

        forvalues j=1/`n_open_terms' {
            local v: word `j' of `open_species_month_vars'
            local s: word `j' of `open_species_values'
            local m: word `j' of `open_month_values'
            replace variable_name="`v'" in `j'
            replace alt_name="`s'" in `j'
            replace cal_month=`m' in `j'
        }

        gen int training_end=`cutoff'
        compress
        save "$output_dir\validation_models\mnl_open_terms_train2010_`cutoff'.dta", replace
    restore
	
/*
local model_vars `open_species_month_vars' `limit_vars' ///
    catch_avail_14d predicted_cost100
	
local model_vars `open_species_month_vars'  `altstate_vars' `altmonth_vars' `altmode_vars' ///
    catch_avail_14d predicted_cost100
*/

local model_vars `open_species_month_vars'  `altstate_vars'  `altmode_vars' ///
    catch_avail_14d predicted_cost100
	
    egen byte tag_case=tag(group)
    quietly count if tag_case
    local ncases=r(N)
    drop tag_case

    *===========================================================================
    * 2. ESTIMATE MNL
    *===========================================================================

    capture noisily asclogit choice `model_vars' [pweight=wp_int], ///
        case(group) alternatives(alt) vce(cluster psu_id)

    local mnl_ok=(_rc==0)
    if `mnl_ok' local mnl_ok=(e(converged)==1)

    if `mnl_ok' {
        local conv=e(converged)
        local ll=e(ll)
        local k=e(rank)
        local aic=-2*`ll'+2*`k'
        local bic=-2*`ll'+ln(`ncases')*`k'

        estimates save "$output_dir\validation_models\mnl_train2010_`cutoff'.ster", replace
        post `postfit' (`forecast_year') (`cutoff') ("MNL") (`conv') (`ll') (`k') (`ncases') (`aic') (`bic')
    }
    else {
        di as error "MNL failed or did not converge for forecast year `forecast_year'"
        post `postfit' (`forecast_year') (`cutoff') ("MNL") (0) (.) (.) (`ncases') (.) (.)
    }

	*===========================================================================
	* 3. BUILD FORECAST-YEAR REGULATION LOOKUP
	*
	* Forecast regulations are mapped onto cutoff-year trips using the same
	* state, mode, species, calendar month, and calendar day.
	*===========================================================================
	local cutoff =2023
	local forecast_year=2024
	preserve

		use "$input_dir\daily_rec_regulations_2010_2025.dta", clear
		capture drop state_mode state_mode2
		rename prim1_common alt_name

		keep if year==`forecast_year'

		* Match the numeric mode coding in choice_data_master15.dta
		gen byte mode_numeric=1 if mode=="fh"
		replace mode_numeric=2 if mode=="pr"

		assert !missing(mode_numeric)

		drop mode
		rename mode_numeric mode

		* date is already the actual date in the forecast year
		keep state mode date alt_name open bag min

		isid state mode date alt_name

		tempfile forecast_regs
		save `forecast_regs', replace

	restore


	*===========================================================================
	* 4. BUILD FORECAST INPUTS FROM THE FINAL TRAINING YEAR
	*===========================================================================

	use "$output_dir\choice_data_master15.dta", clear

	keep if year==`cutoff'

	* Confirm that these are complete cutoff-year choice occasions
	bysort group: assert _N==15
	bysort group: egen byte nchoice_check=total(choice)
	assert nchoice_check==1
	drop nchoice_check

	* Preserve the original cutoff-year date for documentation
	rename date source_date
	format source_date %td

	* Construct the corresponding calendar date in the forecast year
	gen double date=mdy(cal_month, cal_day, `forecast_year')
	format date %td

	* Handle February 29 when forecasting into a non-leap year.
	* This maps February 29 source observations to February 28.
	replace date=mdy(2,28,`forecast_year') if missing(date) & cal_month==2 & cal_day==29

	assert !missing(date)

	* Remove cutoff-year regulations
	drop open bag min

	* Record the number of cutoff-year forecast rows
	local n_before=_N

	* Attach actual forecast-year regulations
	merge m:1 state mode date alt_name using `forecast_regs', ///
		keep(master match)

	* All cutoff-year observations must match forecast regulations
	assert _merge==3
	assert _N==`n_before'

	drop _merge

	* Confirm that forecast regulations are complete
	assert !missing(open, bag, min)

	di as result "All " %12.0fc _N ///
		" cutoff-year alternative rows matched forecast-year regulations."
	
	*Recreate forecast regulation variables
	* Species × month opening variables
	forvalues j=1/`n_open_terms' {
		local v: word `j' of `open_species_month_vars'
		local s: word `j' of `open_species_values'
		local m: word `j' of `open_month_values'

		capture drop `v'
		gen byte `v'=(alt_name=="`s'" & cal_month==`m' & open==1)
	}
	* Alternative × month
	local n_altmonth: word count `altmonth_vars'

	forvalues j=1/`n_altmonth' {
		local v: word `j' of `altmonth_vars'
		local a: word `j' of `altmonth_alts'
		local c: word `j' of `altmonth_cells'

		capture drop `v'
		gen byte `v'=(alt==`a' & cal_month==`c')
	}

	* Alternative × state
	local n_altstate: word count `altstate_vars'

	forvalues j=1/`n_altstate' {
		local v: word `j' of `altstate_vars'
		local a: word `j' of `altstate_alts'
		local c: word `j' of `altstate_cells'

		capture drop `v'
		gen byte `v'=(alt==`a' & state_id==`c')
	}

	* Alternative × mode
	local n_altmode: word count `altmode_vars'

	forvalues j=1/`n_altmode' {
		local v: word `j' of `altmode_vars'
		local a: word `j' of `altmode_alts'
		local c: word `j' of `altmode_cells'

		capture drop `v'
		gen byte `v'=(alt==`a' & mode_id==`c')
	}

	foreach s in atlanticcod haddock {

		capture drop bag_`s'
		capture drop size_`s'

		if `n_bag_`s''>0 & `n_bag_values_`s''>=2 {
			gen double bag_`s'=cond(alt_name=="`s'" & open==1, ///
				bag-`mean_bag_`s'', 0)
		}

		if `n_size_`s''>0 & `n_size_values_`s''>=2 {
			gen double size_`s'=cond(alt_name=="`s'" & open==1, ///
				min-`mean_size_`s'', 0)
		}
	}

	tempfile forecast_full15
	save `forecast_full15', replace


	* Confirm frozen explanatory conditions
	assert year==`cutoff'
	assert year(source_date)==`cutoff'
	assert year(date)==`forecast_year'

	* Confirm that all regulation records matched
	*assert !missing(open, bag, min)
	assert !missing(open)

	* Inspect the mapping
	list state mode alt_name source_date date open bag min ///
		if inlist(alt_name,"atlanticcod","haddock") in 1/100, ///
		sepby(state mode alt_name) noobs
		
	
    *===========================================================================
    * 5. MNL FORECAST AND VALIDATION
    *===========================================================================
	
	if `mnl_ok' {
		use `forecast_full15', clear
		estimates use "$output_dir\validation_models\mnl_train2010_`cutoff'.ster"

		predict double phat, pr

		bysort group: egen double psum=total(phat)
		assert abs(psum-1)<1e-6
		drop psum

		gen double predicted_trips=wp_int*phat
	}

	preserve

		collapse (sum) predicted_trips, by(alt_name)

		egen double total_predicted=total(predicted_trips)
		gen double predicted_share=predicted_trips/total_predicted

		tempfile predicted_species
		save `predicted_species', replace

	restore

	preserve

		use "$output_dir\choice_data_master15.dta", clear
		keep if year==`forecast_year'

		gen double observed_trips=wp_int*choice

		collapse (sum) observed_trips, by(alt_name)

		egen double total_observed=total(observed_trips)
		gen double observed_share=observed_trips/total_observed

		merge 1:1 alt_name using `predicted_species'
		assert _merge==3
		drop _merge

		gen double share_error=predicted_share-observed_share
		gen double abs_share_error=abs(share_error)
		gen double sq_share_error=share_error^2

		quietly summarize abs_share_error, meanonly
		local mae_share=r(mean)
		local tvd=.5*r(sum)

		quietly summarize sq_share_error, meanonly
		local rmse_share=sqrt(r(mean))

		list alt_name observed_share predicted_share share_error, noobs

	restore
	
	

    if `mnl_ok' {
        use `forecast_full15', clear
        estimates use "$output_dir\validation_models\mnl_train2010_`cutoff'.ster"

        capture noisily predict double phat, pr

        if _rc==0 {
            bysort group: egen double psum=total(phat)
            quietly summarize psum, meanonly
            di as result "MNL probability sum range: " r(min) " - " r(max)
            assert abs(psum-1)<1e-6
            drop psum

            * Case-level validation metrics
            gen double logloss_i=-ln(max(phat,1e-300)) if choice==1
            gen double w_logloss=wp_int*logloss_i if choice==1
            gen double w_choice=wp_int if choice==1
            egen double total_wll=total(w_logloss)
            egen double total_wc=total(w_choice)
            quietly summarize total_wll, meanonly
            local totwll=r(mean)
            quietly summarize total_wc, meanonly
            local totwc=r(mean)
            local logloss=`totwll'/`totwc'

            gen double wpchosen=wp_int*phat if choice==1
            egen double total_wpchosen=total(wpchosen)
            quietly summarize total_wpchosen, meanonly
            local mean_pchosen=r(mean)/`totwc'

            gen double brier_component=(phat-choice)^2
            bysort group: egen double brier_case=total(brier_component)
            egen byte case_tag=tag(group)
            gen double w_brier=wp_int*brier_case if case_tag
            gen double w_case=wp_int if case_tag
            egen double total_wbrier=total(w_brier)
            egen double total_wcase=total(w_case)
            quietly summarize total_wbrier, meanonly
            local twb=r(mean)
            quietly summarize total_wcase, meanonly
            local twc=r(mean)
            local brier=`twb'/`twc'

            bysort group: egen double pmax=max(phat)
            gen byte correct_top=(choice==1 & abs(phat-pmax)<1e-12)
            bysort group: egen byte correct_case=max(correct_top)
            gen double w_correct=wp_int*correct_case if case_tag
            egen double total_wcorrect=total(w_correct)
            quietly summarize total_wcorrect, meanonly
            local top1=r(mean)/`twc'

            * Trip totals used by species-level and monthly validation
            gen double observed_trips=wp_int*choice
            gen double predicted_trips=wp_int*phat

            * Monthly species results
            preserve
                collapse (sum) observed_trips predicted_trips, by(cal_month alt_name)
                bysort cal_month: egen double total_observed=total(observed_trips)
                bysort cal_month: egen double total_predicted=total(predicted_trips)
                gen double observed_share=observed_trips/total_observed
                gen double predicted_share=predicted_trips/total_predicted
                gen double trip_error=predicted_trips-observed_trips
                gen double abs_trip_error=abs(trip_error)
                gen double pct_trip_error=100*trip_error/observed_trips if observed_trips>0
                gen double share_error=predicted_share-observed_share
                gen double abs_share_error=abs(share_error)
                gen double sq_share_error=share_error^2
                gen int forecast_year=`forecast_year'
                gen int training_end=`cutoff'
                gen str3 model="MNL"
                append using `monthly_results'
                save `monthly_results', replace
            restore

            * Annual species results
            collapse (sum) observed_trips predicted_trips, by(alt_name)
            egen double total_observed=total(observed_trips)
            egen double total_predicted=total(predicted_trips)
            gen double observed_share=observed_trips/total_observed
            gen double predicted_share=predicted_trips/total_predicted
            gen double trip_error=predicted_trips-observed_trips
            gen double abs_trip_error=abs(trip_error)
            gen double pct_trip_error=100*trip_error/observed_trips if observed_trips>0
            gen double share_error=predicted_share-observed_share
            gen double abs_share_error=abs(share_error)
            gen double sq_share_error=share_error^2

            quietly summarize abs_share_error, meanonly
            local mae_share=r(mean)
            quietly summarize sq_share_error, meanonly
            local rmse_share=sqrt(r(mean))
            quietly summarize abs_share_error, meanonly
            local tvd=.5*r(sum)
            quietly summarize abs_trip_error, meanonly
            local sum_abs_trip=r(sum)
            quietly summarize observed_trips, meanonly
            local sum_obs=r(sum)
            local wape=100*`sum_abs_trip'/`sum_obs'

            post `postval' (`forecast_year') (`cutoff') ("MNL") ///
                (`logloss') (`brier') (`top1') (`mean_pchosen') ///
                (`mae_share') (`rmse_share') (`tvd') (`wape')

            gen int forecast_year=`forecast_year'
            gen int training_end=`cutoff'
            gen str3 model="MNL"
            append using `species_results'
            save `species_results', replace
        }
        else {
            di as error "MNL prediction failed for forecast year `forecast_year'"
        }
    }
}

postclose `postfit'
postclose `postval'

*===============================================================================
* C. SAVE AND DISPLAY VALIDATION OUTPUTS
*===============================================================================

use `species_results', clear
sort forecast_year alt_name
compress
save "$output_dir\rolling_validation_species.dta", replace

use `monthly_results', clear
sort forecast_year cal_month alt_name
format observed_trips predicted_trips %15.0fc
format observed_share predicted_share share_error abs_share_error %9.4f
format pct_trip_error %9.1f
compress
save "$output_dir\rolling_validation_monthly.dta", replace

* Monthly-output QC
bysort forecast_year cal_month: egen double share_obs_check=total(observed_share)
bysort forecast_year cal_month: egen double share_pred_check=total(predicted_share)
assert abs(share_obs_check-1)<1e-6
assert abs(share_pred_check-1)<1e-6
drop share_obs_check share_pred_check

* Overall forecast performance
use "$output_dir\rolling_validation_overall.dta", clear
sort forecast_year
format logloss brier mae_share rmse_share tvd %9.4f
format top1_accuracy mean_pchosen %9.3f
format wape_trip %9.1f
list, noobs

* Model fit
use "$output_dir\rolling_model_fit.dta", clear
sort forecast_year
format ll aic bic %15.1fc
list, noobs

* Annual species predictions
use "$output_dir\rolling_validation_species.dta", clear
format observed_trips predicted_trips %15.0fc
format observed_share predicted_share share_error %9.4f
format pct_trip_error %9.1f
sort forecast_year alt_name
list forecast_year alt_name observed_trips predicted_trips observed_share predicted_share pct_trip_error, ///
    sepby(forecast_year) noobs

*===============================================================================
* D. MNL-ONLY MONTHLY VALIDATION PLOTS
*===============================================================================

use "$output_dir\rolling_validation_monthly.dta", clear

label define month_lbl 1 "Jan" 2 "Feb" 3 "Mar" 4 "Apr" 5 "May" 6 "Jun" ///
    7 "Jul" 8 "Aug" 9 "Sep" 10 "Oct" 11 "Nov" 12 "Dec", replace
label values cal_month month_lbl

twoway ///
    (connected observed_share cal_month if alt_name=="atlanticcod", msymbol(O) msize(small)) ///
    (connected predicted_share cal_month if alt_name=="atlanticcod", msymbol(T) msize(small)), ///
    by(forecast_year, cols(3) note("") compact) ///
    legend(order(1 "Observed" 2 "MNL") rows(1) position(6)) ///
    xlabel(1(1)12, valuelabel angle(45)) ytitle("Share of primary-target trips") xtitle("") ///
    name(cod_monthly_validation, replace)

twoway ///
    (connected observed_share cal_month if alt_name=="haddock", msymbol(O) msize(small)) ///
    (connected predicted_share cal_month if alt_name=="haddock", msymbol(T) msize(small)), ///
    by(forecast_year, cols(3) note("") compact) ///
    legend(order(1 "Observed" 2 "MNL") rows(1) position(6)) ///
    xlabel(1(1)12, valuelabel angle(45)) ytitle("Share of primary-target trips") xtitle("") ///
    name(haddock_monthly_validation, replace)

preserve
    collapse (mean) mae_share=abs_share_error (mean) mse_share=sq_share_error, by(cal_month)
    gen double rmse_share=sqrt(mse_share)

    twoway (connected mae_share cal_month, msymbol(O)), ///
        xlabel(1(1)12, valuelabel angle(45)) ///
        ytitle("Mean absolute share error") xtitle("") legend(off) ///
        name(monthly_mae_validation, replace)
restore

use "$output_dir\rolling_validation_monthly.dta", clear
sort forecast_year cal_month alt_name

