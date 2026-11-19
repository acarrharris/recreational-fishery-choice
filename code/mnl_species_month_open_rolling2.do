
*OpenAI ChatGPT (GPT-5.6 Sol) was used to optimize this code. 

version 19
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
        [MINREGS(integer 2) MINCASES(integer 50) MINCHOICES(integer 3)]

    confirm string variable `species'

    local open_vars
    local open_species_list
    local open_month_list

    * A regulatory record is unique by species, month, state, mode, date, and status.
    * This prevents repeated trip alternatives from inflating regulatory support.
    tempvar regulatory_record
    egen byte `regulatory_record'=tag(`species' `month' state mode date `open') if !missing(`open')

    levelsof `species' if !missing(`open') , local(species_values)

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

			local supported=(`n_open_regs'>=`minregs' & ///
				`n_closed_regs'>=`minregs' & ///
				`n_open_cases'>=`mincases' & ///
				`n_closed_cases'>=`mincases' & ///
				`n_open_choices'>=`minchoices' & ///
				`n_closed_choices'>=`minchoices')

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
capture program drop screen_alt_interactions

program define screen_alt_interactions, rclass

    version 17

    syntax, CELL(varname numeric) PREFIX(name) CELLTAG(name) ///
        [MINCases(integer 50) MINChoices(integer 5)]

    local interaction_vars
    local interaction_alts
    local interaction_species
    local interaction_cells

    local base_alts
    local base_species
    local base_cells

    levelsof alt, local(alternatives)

    foreach a of local alternatives {

        * Species name corresponding to numeric alternative
        quietly levelsof alt_name if alt==`a', local(s) clean

        if "`s'"=="" {
            di as error "No alt_name found for alt=`a'"
            exit 498
        }

        levelsof `cell' if alt==`a', local(cells)

        local supported_cells

        *-----------------------------------------------------------------------
        * Determine supported species-by-cell combinations
        *-----------------------------------------------------------------------

        foreach c of local cells {

            quietly count if alt==`a' & `cell'==`c'
            local n_cases=r(N)

            quietly count if ///
                alt==`a' & `cell'==`c' & choice==1

            local n_chosen=r(N)
            local n_nonchosen=`n_cases'-`n_chosen'

            if `n_cases'>=`mincases' & ///
                `n_chosen'>=`minchoices' {

                local supported_cells `supported_cells' `c'
            }
            else {
                di as text ///
                    "`prefix': excluding `s', `celltag'=`c'; " ///
                    "cases=`n_cases', chosen=`n_chosen', " ///
                    "nonchosen=`n_nonchosen'"
            }
        }

        *-----------------------------------------------------------------------
        * Omit one supported cell per species as the reference
        *-----------------------------------------------------------------------

        local nsupported: word count `supported_cells'

        if `nsupported'>=2 {

            * Use the supported cell with the most choices as the reference
            local base_cell
            local base_nchosen=-1

            foreach c of local supported_cells {

                quietly count if ///
                    alt==`a' & `cell'==`c' & choice==1

                if r(N)>`base_nchosen' {
                    local base_nchosen=r(N)
                    local base_cell=`c'
                }
            }

            local base_alts    `base_alts' `a'
            local base_species `base_species' `s'
            local base_cells   `base_cells' `base_cell'

            di as result ///
                "`prefix': `s' reference `celltag'=`base_cell'; " ///
                "chosen observations=`base_nchosen'"

            foreach c of local supported_cells {

                if `c'!=`base_cell' {

                    local newvar `prefix'_`s'_`celltag'`c'

                    if strlen("`newvar'")>32 {
                        di as error ///
                            "Generated variable name exceeds 32 characters: `newvar'"
                        exit 198
                    }

                    capture drop `newvar'

                    gen byte `newvar'= ///
                        (alt_name=="`s'" & `cell'==`c')

                    label variable `newvar' ///
                        "`s': `celltag' `c' relative to `celltag' `base_cell'"

                    local interaction_vars    `interaction_vars' `newvar'
                    local interaction_alts    `interaction_alts' `a'
                    local interaction_species `interaction_species' `s'
                    local interaction_cells   `interaction_cells' `c'
                }
            }
        }
        else {
            di as text ///
                "`prefix': no interactions created for `s'; " ///
                "fewer than two supported `celltag' cells"
        }
    }

    return local varlist     "`interaction_vars'"
    return local altlist     "`interaction_alts'"
    return local specieslist "`interaction_species'"
    return local celllist    "`interaction_cells'"

    return local basealtlist     "`base_alts'"
    return local basespecieslist "`base_species'"
    return local baselist        "`base_cells'"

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
mvencode catch_avail_14d  sqrt_catch_avail_14d /*harvest_avail_14d release_avail_14d claim_avail_14d*/, mv(0) override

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
* B. MNL ROLLING-ORIGIN ESTIMATION AND VALIDATION: 2014-2025
*===============================================================================

clear

tempfile species_results monthly_results
save `species_results', emptyok replace
save `monthly_results', emptyok replace

tempname postfit postval postmonth

postfile `postfit' int(forecast_year training_end) str12 model byte converged ///
    double(ll k ncases aic bic) using "$output_dir\rolling_model_fit.dta", replace

postfile `postval' int(forecast_year training_end) str12 model ///
    double(total_observed total_predicted total_ratio mae_share rmse_share tvd ///
    wape_trip_raw wape_trip_scaled) ///
    using "$output_dir\rolling_validation_overall.dta", replace

postfile `postmonth' int(forecast_year training_end) byte cal_month str12 model ///
    double(total_observed total_predicted total_ratio mae_share rmse_share tvd ///
    wape_trip_raw wape_trip_scaled) ///
    using "$output_dir\rolling_validation_monthly_metrics.dta", replace

forvalues forecast_year=2016/2025 {
*	local forecast_year 2016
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
        minregs(2) mincases(50) minchoices(3) 

    local open_species_month_vars `r(varlist)'
    local open_species_values `r(specieslist)'
    local open_month_values `r(monthlist)'

	
	* Alternative × calendar month
	screen_alt_interactions, cell(cal_month) prefix(am) celltag(mnth) ///
		mincases(50) minchoices(5) 

	local altmonth_vars    `r(varlist)'
	local altmonth_alts    `r(altlist)'
	local altmonth_species `r(specieslist)'
	local altmonth_cells   `r(celllist)'

	local altmonth_base_alts    `r(basealtlist)'
	local altmonth_base_species `r(basespecieslist)'
	local altmonth_bases        `r(baselist)'

	di as result "Selected alternative-month controls:"
	di as result "`altmonth_vars'"
	
	* Alternative × state
	screen_alt_interactions, cell(state_id) prefix(ast) celltag(state) ///
		mincases(100) minchoices(10) 

	local altstate_vars    `r(varlist)'
	local altstate_alts    `r(altlist)'
	local altstate_species `r(specieslist)'
	local altstate_cells   `r(celllist)'

	local altstate_base_alts    `r(basealtlist)'
	local altstate_base_species `r(basespecieslist)'
	local altstate_bases        `r(baselist)'

	* Alternative × mode
	screen_alt_interactions, cell(mode_id) prefix(ad) celltag(mode) ///
		mincases(100) minchoices(10) 

	local altmode_vars    `r(varlist)'
	local altmode_alts    `r(altlist)'
	local altmode_species `r(specieslist)'
	local altmode_cells   `r(celllist)'

	local altmode_base_alts    `r(basealtlist)'
	local altmode_base_species `r(basespecieslist)'
	local altmode_bases        `r(baselist)'


	*===============================================================================
	* COD AND HADDOCK BAG- AND SIZE-LIMIT EFFECTS
	* Reference values are calculated from the training sample only.
	*===============================================================================
/*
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
    local min_size_`s'=r(min)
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

*/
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
	
	local model1_vars `open_species_month_vars' sqrt_catch_avail_14d predicted_cost100

	local model2_vars `open_species_month_vars' `altstate_vars' `altmode_vars' ///
		sqrt_catch_avail_14d predicted_cost100

	local model3_vars `open_species_month_vars' `altmonth_vars' ///
		sqrt_catch_avail_14d predicted_cost100

	local model4_vars `open_species_month_vars' `altstate_vars' `altmode_vars' ///
		`altmonth_vars' sqrt_catch_avail_14d predicted_cost100

	local model1_name "basic"
	local model2_name "state_mode"
	local model3_name "month"
	local model4_name "full"

    egen byte tag_case=tag(group)
    quietly count if tag_case
    local ncases=r(N)
    drop tag_case

 *===============================================================================
* 2. ESTIMATE FOUR MNL SPECIFICATIONS
*===============================================================================

local successful_models

forvalues model_num=1/4 {

    if `model_num'==1 {
        local model_vars "`model1_vars'"
        local model_name "`model1_name'"
    }
    else if `model_num'==2 {
        local model_vars "`model2_vars'"
        local model_name "`model2_name'"
    }
    else if `model_num'==3 {
        local model_vars "`model3_vars'"
        local model_name "`model3_name'"
    }
    else if `model_num'==4 {
        local model_vars "`model4_vars'"
        local model_name "`model4_name'"
    }

    di as text _newline "Estimating `model_name': `model_vars'"

    capture noisily asclogit choice `model_vars' [pweight=wp_int], ///
        case(group) alternatives(alt) ///
        casevars(`history_casevars') ///
        vce(cluster psu_id)

    local mnl_ok=(_rc==0)

    if `mnl_ok' {
        local mnl_ok=(e(converged)==1)
    }

    if `mnl_ok' {

        local successful_models `successful_models' `model_num'

        local conv=e(converged)
        local ll=e(ll)
        local k=e(rank)
        local aic=-2*`ll'+2*`k'
        local bic=-2*`ll'+ln(`ncases')*`k'

        estimates save ///
            "$output_dir\validation_models\mnl_`model_name'_train2010_`cutoff'.ster", ///
            replace

        post `postfit' (`forecast_year') (`cutoff') ("`model_name'") ///
            (`conv') (`ll') (`k') (`ncases') (`aic') (`bic')
    }
    else {
        di as error ///
            "`model_name' failed or did not converge for forecast year `forecast_year'"

        post `postfit' (`forecast_year') (`cutoff') ("`model_name'") ///
            (0) (.) (.) (`ncases') (.) (.)
    }
}

if "`successful_models'"=="" {
    di as error "All four models failed for forecast year `forecast_year'"
    continue
}

    *===========================================================================
    * 3. BUILD FORECAST-YEAR REGULATION LOOKUP
    *===========================================================================
	
	*local forecast_year=2016
	*local cutoff=2015
    
	preserve
        use "$input_dir\daily_rec_regulations_2010_2025.dta", clear
        capture drop state_mode state_mode2
        rename prim1_common alt_name
        keep if year==`forecast_year'

        gen byte mode_numeric=1 if mode=="fh"
        replace mode_numeric=2 if mode=="pr"
        assert !missing(mode_numeric)
        drop mode
        rename mode_numeric mode

        keep state mode date alt_name open bag min
        isid state mode date alt_name

        tempfile forecast_regs
        save `forecast_regs', replace
    restore

    *===========================================================================
    * 4. FREEZE CHOICE OCCASIONS AT CUTOFF YEAR AND REPLACE ONLY REGULATIONS
    *===========================================================================

    use "$output_dir\choice_data_master15.dta", clear
    keep if year==`cutoff'

    bysort group: assert _N==15
    bysort group: egen byte nchoice_check=total(choice)
    assert nchoice_check==1
    drop nchoice_check

    rename date source_date
    format source_date %td
    gen double date=mdy(cal_month,cal_day,`forecast_year')
    format date %td
    replace date=mdy(2,28,`forecast_year') if missing(date) & cal_month==2 & cal_day==29
    assert !missing(date)

    drop open bag min
    local n_before=_N

    merge m:1 state mode date alt_name using `forecast_regs', keep(master match)
    assert _merge==3
    assert _N==`n_before'
    drop _merge
    *assert !missing(open,bag,min)
    assert !missing(open)

    * Recreate forecast-year species x month opening terms.
    forvalues j=1/`n_open_terms' {
        local v: word `j' of `open_species_month_vars'
        local s: word `j' of `open_species_values'
        local m: word `j' of `open_month_values'
        capture drop `v'
        gen byte `v'=(alt_name=="`s'" & cal_month==`m' & open==1)
    }

	
    * Recreate alternative x month controls from frozen cutoff-year occasions.
	local n_altmonth: word count `altmonth_vars'

	if `n_altmonth'>0 {

		forvalues j=1/`n_altmonth' {

			local v: word `j' of `altmonth_vars'
			local s: word `j' of `altmonth_species'
			local c: word `j' of `altmonth_cells'

			capture drop `v'

			gen byte `v'= ///
				(alt_name=="`s'" & cal_month==`c')
		}
	}

    * Recreate alternative x state controls.
	local n_altstate: word count `altstate_vars'

	if `n_altstate'>0 {

		forvalues j=1/`n_altstate' {

			local v: word `j' of `altstate_vars'
			local s: word `j' of `altstate_species'
			local c: word `j' of `altstate_cells'

			capture drop `v'

			gen byte `v'= ///
				(alt_name=="`s'" & state_id==`c')
		}
	}

    * Recreate alternative x mode controls.
	local n_altmode: word count `altmode_vars'

	if `n_altmode'>0 {

		forvalues j=1/`n_altmode' {

			local v: word `j' of `altmode_vars'
			local s: word `j' of `altmode_species'
			local c: word `j' of `altmode_cells'

			capture drop `v'

			gen byte `v'= ///
				(alt_name=="`s'" & mode_id==`c')
		}
	}
/*
    * Recreate cod and haddock bag/size terms using forecast regulations and
    * training-period centering values.
    foreach s in atlanticcod haddock {
        capture drop bag_`s'
        capture drop size_`s'

        if `n_bag_`s''>0 & `n_bag_values_`s''>=2 {
            gen double bag_`s'=cond(alt_name=="`s'" & open==1,bag-`mean_bag_`s'',0)
        }

        if `n_size_`s''>0 & `n_size_values_`s''>=2 {
            gen double size_`s'=cond(alt_name=="`s'" & open==1,min-`mean_size_`s'',0)
        }
    }

    assert year==`cutoff'
    assert year(source_date)==`cutoff'
    assert year(date)==`forecast_year'
*/
    tempfile forecast_full15
    save `forecast_full15', replace

	*===============================================================================
* ACTUAL FORECAST-YEAR OUTCOMES—SHARED BY ALL MODELS
*===============================================================================

	preserve
		use "$output_dir\choice_data_master15.dta", clear
		keep if year==`forecast_year'
		gen double observed_trips=wp_int*choice
        collapse (sum) observed_trips, by(alt_name)
        tempfile observed_species
        save `observed_species', replace
    restore
	
	preserve
		use "$output_dir\choice_data_master15.dta", clear
		keep if year==`forecast_year'
		gen double observed_trips=wp_int*choice
		collapse (sum) observed_trips, by(cal_month alt_name)
		tempfile observed_month_species
		save `observed_month_species', replace
	restore
	
*===============================================================================
* 5. PREDICT AND VALIDATE EVERY SUCCESSFUL MODEL
*===============================================================================

foreach model_num of local successful_models {

    if `model_num'==1 {
        local model_vars "`model1_vars'"
        local model_name "`model1_name'"
    }
    else if `model_num'==2 {
        local model_vars "`model2_vars'"
        local model_name "`model2_name'"
    }
    else if `model_num'==3 {
        local model_vars "`model3_vars'"
        local model_name "`model3_name'"
    }
    else if `model_num'==4 {
        local model_vars "`model4_vars'"
        local model_name "`model4_name'"
    }

    di as text _newline ///
        "Predicting `forecast_year' with `model_name'"

    use `forecast_full15', clear

    estimates use ///
        "$output_dir\validation_models\mnl_`model_name'_train2010_`cutoff'.ster"

    capture noisily predict double phat, pr

    if _rc {
        di as error ///
            "`model_name' prediction failed for forecast year `forecast_year'"
        continue
    }

    * Confirm complete probabilities
    gen byte missing_phat=missing(phat)
    bysort group: egen byte n_missing_phat=total(missing_phat)
    egen byte case_tag=tag(group)

    quietly count if n_missing_phat>0 & case_tag
    if r(N)>0 {
        di as error r(N) ///
            " choice occasions have missing predictions for `model_name'"

        foreach v of local model_vars {
            quietly count if missing(`v') & n_missing_phat>0
            if r(N)>0 {
                di as error "`v' missing in " r(N) " affected rows"
            }
        }

        continue
    }

    drop missing_phat n_missing_phat case_tag

    bysort group: egen double psum=total(phat)
    quietly summarize psum, meanonly

    di as result "`model_name' probability sum range: " ///
        %9.7f r(min) " - " %9.7f r(max)

    assert abs(psum-1)<1e-6
    drop psum

    gen double predicted_trips=wp_int*phat

    preserve
        collapse (sum) predicted_trips, by(alt_name)
        tempfile predicted_species
        save `predicted_species', replace
    restore

    preserve
        collapse (sum) predicted_trips, by(cal_month alt_name)
        tempfile predicted_month_species
        save `predicted_month_species', replace
    restore

    *===========================================================================
    * 6. ACTUAL FORECAST-YEAR OUTCOMES
    *===========================================================================

    use "$output_dir\choice_data_master15.dta", clear
    keep if year==`forecast_year'
    gen double observed_trips=wp_int*choice

    preserve
        collapse (sum) observed_trips, by(alt_name)
        tempfile observed_species
        save `observed_species', replace
    restore

    collapse (sum) observed_trips, by(cal_month alt_name)
    tempfile observed_month_species
    save `observed_month_species', replace

    *===========================================================================
    * 7. ANNUAL SPECIES COMPARISONS AND METRICS
    *===========================================================================

    use `observed_species', clear
    merge 1:1 alt_name using `predicted_species'
    assert _merge==3
    drop _merge

    egen double total_observed=total(observed_trips)
    egen double total_predicted=total(predicted_trips)
    gen double total_ratio=total_predicted/total_observed
    gen double observed_share=observed_trips/total_observed
    gen double predicted_share=predicted_trips/total_predicted

    * Rescaling isolates allocation error from changes in total participation.
    gen double predicted_trips_scaled=predicted_share*total_observed
    gen double trip_error_raw=predicted_trips-observed_trips
    gen double abs_trip_error_raw=abs(trip_error_raw)
    gen double trip_error_scaled=predicted_trips_scaled-observed_trips
    gen double abs_trip_error_scaled=abs(trip_error_scaled)
    gen double pct_trip_error_raw=100*trip_error_raw/observed_trips if observed_trips>0
    gen double pct_trip_error_scaled=100*trip_error_scaled/observed_trips if observed_trips>0
    gen double share_error=predicted_share-observed_share
    gen double abs_share_error=abs(share_error)
    gen double sq_share_error=share_error^2

    quietly summarize total_observed, meanonly
    local annual_observed=r(mean)
    quietly summarize total_predicted, meanonly
    local annual_predicted=r(mean)
    local annual_ratio=`annual_predicted'/`annual_observed'
    quietly summarize abs_share_error, meanonly
    local annual_mae=r(mean)
    local annual_tvd=.5*r(sum)
    quietly summarize sq_share_error, meanonly
    local annual_rmse=sqrt(r(mean))
    quietly summarize abs_trip_error_raw, meanonly
    local annual_wape_raw=100*r(sum)/`annual_observed'
    quietly summarize abs_trip_error_scaled, meanonly
    local annual_wape_scaled=100*r(sum)/`annual_observed'

	post `postval' (`forecast_year') (`cutoff') ("`model_name'") ///
		(`annual_observed') (`annual_predicted') (`annual_ratio') ///
		(`annual_mae') (`annual_rmse') (`annual_tvd') ///
		(`annual_wape_raw') (`annual_wape_scaled')

    gen int forecast_year=`forecast_year'
    gen int training_end=`cutoff'
	gen str12 model="`model_name'"
    append using `species_results'
    save `species_results', replace

    *===========================================================================
    * 8. MONTH-SPECIFIC SPECIES COMPARISONS AND METRICS
    *===========================================================================

    use `observed_month_species', clear
    gen byte has_observed=1
    merge 1:1 cal_month alt_name using `predicted_month_species'
    gen byte has_predicted=(_merge!=1)
    replace has_observed=0 if _merge==2
    drop _merge

    replace observed_trips=0 if missing(observed_trips)
    replace predicted_trips=0 if missing(predicted_trips)

    bysort cal_month: egen byte month_has_observed=max(has_observed)
    bysort cal_month: egen byte month_has_predicted=max(has_predicted)
    gen byte comparable_month=month_has_observed & month_has_predicted

    bysort cal_month: egen double total_observed=total(observed_trips)
    bysort cal_month: egen double total_predicted=total(predicted_trips)
    gen double total_ratio=total_predicted/total_observed if comparable_month & total_observed>0
    gen double observed_share=observed_trips/total_observed if total_observed>0
    gen double predicted_share=predicted_trips/total_predicted if total_predicted>0
    gen double predicted_trips_scaled=predicted_share*total_observed if comparable_month
    gen double trip_error_raw=predicted_trips-observed_trips if comparable_month
    gen double abs_trip_error_raw=abs(trip_error_raw)
    gen double trip_error_scaled=predicted_trips_scaled-observed_trips if comparable_month
    gen double abs_trip_error_scaled=abs(trip_error_scaled)
    gen double pct_trip_error_raw=100*trip_error_raw/observed_trips if observed_trips>0 & comparable_month
    gen double pct_trip_error_scaled=100*trip_error_scaled/observed_trips if observed_trips>0 & comparable_month
    gen double share_error=predicted_share-observed_share if comparable_month
    gen double abs_share_error=abs(share_error)
    gen double sq_share_error=share_error^2

    levelsof cal_month if comparable_month, local(comparable_months)
    foreach m of local comparable_months {
        quietly summarize total_observed if cal_month==`m', meanonly
        local month_observed=r(mean)
        quietly summarize total_predicted if cal_month==`m', meanonly
        local month_predicted=r(mean)
        local month_ratio=`month_predicted'/`month_observed'
        quietly summarize abs_share_error if cal_month==`m', meanonly
        local month_mae=r(mean)
        local month_tvd=.5*r(sum)
        quietly summarize sq_share_error if cal_month==`m', meanonly
        local month_rmse=sqrt(r(mean))
        quietly summarize abs_trip_error_raw if cal_month==`m', meanonly
        local month_wape_raw=100*r(sum)/`month_observed'
        quietly summarize abs_trip_error_scaled if cal_month==`m', meanonly
        local month_wape_scaled=100*r(sum)/`month_observed'

	post `postmonth' (`forecast_year') (`cutoff') (`m') ("`model_name'") ///
		(`month_observed') (`month_predicted') (`month_ratio') ///
		(`month_mae') (`month_rmse') (`month_tvd') ///
		(`month_wape_raw') (`month_wape_scaled')
    }

    gen int forecast_year=`forecast_year'
    gen int training_end=`cutoff'
	gen str12 model="`model_name'"
    append using `monthly_results'
    save `monthly_results', replace

} // end prediction loop over successful models

} // end rolling forecast-year loop

postclose `postfit'
postclose `postval'
postclose `postmonth'

*===============================================================================
* C. SAVE AND DISPLAY OUTPUTS
*===============================================================================

use `species_results', clear
sort model forecast_year alt_name
format observed_trips predicted_trips predicted_trips_scaled %15.0fc
format observed_share predicted_share share_error %9.4f
format pct_trip_error_raw pct_trip_error_scaled %9.1f
compress
save "$output_dir\rolling_validation_species.dta", replace

use `monthly_results', clear
sort model forecast_year cal_month alt_name
format observed_trips predicted_trips predicted_trips_scaled %15.0fc
format observed_share predicted_share share_error %9.4f
format pct_trip_error_raw pct_trip_error_scaled %9.1f
compress
save "$output_dir\rolling_validation_monthly.dta", replace


use "$output_dir\rolling_validation_overall.dta", clear

collapse ///
    (mean) mean_mae_share=mae_share ///
           mean_rmse_share=rmse_share ///
           mean_tvd=tvd ///
           mean_wape_raw=wape_trip_raw ///
           mean_wape_scaled=wape_trip_scaled ///
    (count) n_forecasts=tvd, ///
    by(model)

sort mean_tvd
gen int rank_tvd=_n

format mean_mae_share mean_rmse_share mean_tvd %9.4f
format mean_wape_raw mean_wape_scaled %9.1f

list, noobs
save "$output_dir\rolling_model_comparison_overall.dta", replace



use "$output_dir\rolling_validation_monthly_metrics.dta", clear
collapse ///
    (mean) mean_monthly_mae=mae_share ///
           mean_monthly_rmse=rmse_share ///
           mean_monthly_tvd=tvd ///
           mean_monthly_wape_raw=wape_trip_raw ///
           mean_monthly_wape_scaled=wape_trip_scaled ///
    (count) n_month_forecasts=tvd, ///
    by(model)

sort mean_monthly_tvd
gen int rank_monthly_tvd=_n

format mean_monthly_mae mean_monthly_rmse mean_monthly_tvd %9.4f
format mean_monthly_wape_raw mean_monthly_wape_scaled %9.1f

list, noobs
save "$output_dir\rolling_model_comparison_monthly.dta", replace

use "$output_dir\rolling_model_fit.dta", clear
sort forecast_year
format ll aic bic %15.1fc
list, noobs



*===============================================================================
* D. FINAL MODELS: ESTIMATE ALL FOUR SPECIFICATIONS USING FULL SAMPLE
*===============================================================================

use "$output_dir\choice_data_master15.dta", clear

*-------------------------------------------------------------------------------
* 1. SCREEN INTERACTIONS USING THE FULL ESTIMATION SAMPLE
*-------------------------------------------------------------------------------

* Species x month retention-opening effects
screen_species_month_open, ///
    species(alt_name) month(cal_month) open(open) ///
    minregs(2) mincases(50) minchoices(3)

local open_species_month_vars `r(varlist)'

di as result "Full-sample species-month opening effects:"
di as result "`open_species_month_vars'"


* Alternative x calendar month
screen_alt_interactions, ///
    cell(cal_month) prefix(am) celltag(mnth) ///
    mincases(50) minchoices(5)

local altmonth_vars `r(varlist)'

di as result "Full-sample alternative-month controls:"
di as result "`altmonth_vars'"


* Alternative x state
screen_alt_interactions, ///
    cell(state_id) prefix(ast) celltag(state) ///
    mincases(100) minchoices(10)

local altstate_vars `r(varlist)'

di as result "Full-sample alternative-state controls:"
di as result "`altstate_vars'"


* Alternative x fishing mode
screen_alt_interactions, ///
    cell(mode_id) prefix(ad) celltag(mode) ///
    mincases(100) minchoices(10)

local altmode_vars `r(varlist)'

*===============================================================================
* CLEAN LABELS FOR SPECIES x MONTH OPENING EFFECTS
*===============================================================================

local n_open_terms: word count `open_species_month_vars'

forvalues j=1/`n_open_terms' {

    local v: word `j' of `open_species_month_vars'

    * Extract species and month from variable name
    * Example: open_atlanticcod_mnth5
    local temp = subinstr("`v'", "open_", "", 1)
    local pos  = strpos("`temp'", "_mnth")

    local sp = substr("`temp'", 1, `pos'-1)
    local mn = real(substr("`temp'", `pos'+5, .))

    * Species label
    local splabel "`sp'"
    if "`sp'"=="atlanticcod"    local splabel "Atlantic cod"
    if "`sp'"=="haddock"        local splabel "Haddock"
    if "`sp'"=="stripedbass"    local splabel "Striped bass"
    if "`sp'"=="blackseabass"   local splabel "Black sea bass"
    if "`sp'"=="summerflounder" local splabel "Summer flounder"
    if "`sp'"=="bluefish"       local splabel "Bluefish"
    if "`sp'"=="pollock"        local splabel "Pollock"
    if "`sp'"=="winterflounder" local splabel "Winter flounder"
    if "`sp'"=="scup"           local splabel "Scup"
    if "`sp'"=="tautog"         local splabel "Tautog"

    * Month label
    local mnlabel ""
    if `mn'==1  local mnlabel "January"
    if `mn'==2  local mnlabel "February"
    if `mn'==3  local mnlabel "March"
    if `mn'==4  local mnlabel "April"
    if `mn'==5  local mnlabel "May"
    if `mn'==6  local mnlabel "June"
    if `mn'==7  local mnlabel "July"
    if `mn'==8  local mnlabel "August"
    if `mn'==9  local mnlabel "September"
    if `mn'==10 local mnlabel "October"
    if `mn'==11 local mnlabel "November"
    if `mn'==12 local mnlabel "December"

    label variable `v' "`splabel': retention open × `mnlabel'"
}


di as result "Full-sample alternative-mode controls:"
di as result "`altmode_vars'"


*-------------------------------------------------------------------------------
* 2. DEFINE THE FOUR FINAL SPECIFICATIONS
*-------------------------------------------------------------------------------

local model1_vars `open_species_month_vars' ///
    sqrt_catch_avail_14d predicted_cost100

local model2_vars `open_species_month_vars' ///
    `altstate_vars' `altmode_vars' ///
    sqrt_catch_avail_14d predicted_cost100

local model3_vars `open_species_month_vars' ///
    `altmonth_vars' ///
    sqrt_catch_avail_14d predicted_cost100

local model4_vars `open_species_month_vars' ///
    `altstate_vars' `altmode_vars' `altmonth_vars' ///
    sqrt_catch_avail_14d predicted_cost100


* Names used internally
local model1_name "basic"
local model2_name "state_mode"
local model3_name "month"
local model4_name "full"


*-------------------------------------------------------------------------------
* 3. ESTIMATE AND STORE ALL FOUR MODELS
*-------------------------------------------------------------------------------

estimates clear

forvalues m=1/4 {

    local model_vars "`model`m'_vars'"
    local model_name "`model`m'_name'"

    di as text _newline "=============================================================="
    di as text "Estimating final model `m': `model_name'"
    di as text "=============================================================="

    asclogit choice `model_vars' [pweight=wp_int], ///
        case(group) alternatives(alt) ///
        casevars(`history_casevars') ///
        vce(cluster psu_id)

    estimates store M`m'

	local ncases=e(N_case)
	local k=e(rank)
	local ll=e(ll)

	estadd scalar AIC=-2*`ll' + 2*`k'
	estadd scalar BIC=-2*`ll' + ln(`ncases')*`k'

    estimates save ///
        "$output_dir\mnl_final_`model_name'.ster", ///
        replace
}


*===============================================================================
* 4. PUBLICATION-READY MODEL COMPARISON TABLE
*===============================================================================

collect clear
collect create final_models

*-------------------------------------------------------------------------------
* A. Collect coefficients, SEs, p-values, and model statistics
*-------------------------------------------------------------------------------

forvalues m=1/4 {

    estimates restore M`m'

    * Number of choice occasions rather than alternative-level observations
    tempvar case_tag
    quietly egen byte `case_tag'=tag(group) if e(sample)
    quietly count if `case_tag'
    local ncases=r(N)
    quietly drop `case_tag'

    * Model statistics
    local ll=e(ll)
    local k=e(rank)
    local aic=-2*`ll' + 2*`k'
    local bic=-2*`ll' + ln(`ncases')*`k'

    * Coefficients, SEs, and p-values
    collect get _r_b _r_se _r_p, ///
        tags(model[M`m'])

    * Fit statistics
    collect get ///
        N_cases=`ncases' ///
        ll=`ll' ///
        AIC=`aic' ///
        BIC=`bic', ///
        tags(model[M`m'])
}


*-------------------------------------------------------------------------------
* B. Add indicators for included controls
*-------------------------------------------------------------------------------

* M1: opening effects only
collect get Month_FE="No" State_FE="No" Mode_FE="No", ///
    tags(model[M1])

* M2: state + mode
collect get Month_FE="No" State_FE="Yes" Mode_FE="Yes", ///
    tags(model[M2])

* M3: month
collect get Month_FE="Yes" State_FE="No" Mode_FE="No", ///
    tags(model[M3])

* M4: month + state + mode
collect get Month_FE="Yes" State_FE="Yes" Mode_FE="Yes", ///
    tags(model[M4])


*-------------------------------------------------------------------------------
* C. Labels
*-------------------------------------------------------------------------------

collect label levels model ///
    M1 "M1" ///
    M2 "M2" ///
    M3 "M3" ///
    M4 "M4", modify

collect label levels result ///
    N_cases  "Choice occasions" ///
    ll       "Log likelihood" ///
    AIC      "AIC" ///
    BIC      "BIC" ///
    Month_FE "Species × month controls" ///
    State_FE "Species × state controls" ///
    Mode_FE  "Species × mode controls", modify


*-------------------------------------------------------------------------------
* D. Labels for main explanatory variables
*-------------------------------------------------------------------------------

label variable sqrt_catch_avail_14d "Expected catch"
label variable predicted_cost100 "Predicted trip cost ($100)"


*-------------------------------------------------------------------------------
* E. Variables to display
*
* Keep nuisance state/month/mode coefficients out of the table.
*-------------------------------------------------------------------------------

local table_vars `open_species_month_vars' ///
    sqrt_catch_avail_14d predicted_cost100

* Add case-specific fishing-history variables if used
local table_vars `table_vars' `history_casevars'


*-------------------------------------------------------------------------------
* F. Table layout
*-------------------------------------------------------------------------------

collect layout ///
    (colname[`table_vars']#result[_r_b _r_se] ///
     result[Month_FE State_FE Mode_FE N_cases ll AIC BIC]) ///
    (model[M1 M2 M3 M4])


*-------------------------------------------------------------------------------
* G. Coefficient formatting
*-------------------------------------------------------------------------------

* Coefficients
collect style cell result[_r_b], ///
    nformat(%9.3f)

* Standard errors in parentheses
collect style cell result[_r_se], ///
    nformat(%9.3f) ///
    sformat("(%s)")

* Significance stars based on p-values
collect stars _r_p ///
    0.10 "*" ///
    0.05 "**" ///
    0.01 "***", ///
    attach(_r_b)


*-------------------------------------------------------------------------------
* H. Model-statistic formatting
*-------------------------------------------------------------------------------

collect style cell result[N_cases], ///
    nformat(%12.0fc)

collect style cell result[ll AIC BIC], ///
    nformat(%12.1fc)


*-------------------------------------------------------------------------------
* I. Headers and overall appearance
*-------------------------------------------------------------------------------

* Don't print separate "Coefficient" and "Standard error" headings
collect style header result[_r_b _r_se], level(hide)

* Hide redundant result header for model statistics
collect style header result[Month_FE State_FE Mode_FE N_cases ll AIC BIC], ///
    level(label)

* Put coefficient and SE on separate lines within each model column
collect style column, extraspace(1)

* Align numeric entries
collect style cell result[_r_b _r_se N_cases ll AIC BIC], ///
    halign(center)

* Center control indicators
collect style cell result[Month_FE State_FE Mode_FE], ///
    halign(center)


*-------------------------------------------------------------------------------
* J. Title and notes
*-------------------------------------------------------------------------------

collect title ///
    "Multinomial logit estimates of recreational target-species choice"

collect notes ///
    "Cluster-robust standard errors in parentheses."

collect notes ///
    "Standard errors are clustered by primary sampling unit."

collect notes ///
    "All specifications include species-by-month retention-opening effects."

collect notes ///
    "* p<0.10, ** p<0.05, *** p<0.01."


*-------------------------------------------------------------------------------
* K. Preview
*-------------------------------------------------------------------------------

collect preview

* Export publication-ready table to Word
collect export "$output_dir\final_model_results.docx", ///
    as(docx) ///
    replace



*===============================================================================
* MONTHLY PREDICTED SHARES VERSUS MRIP BOOTSTRAP UNCERTAINTY
*===============================================================================

gr drop _all

local species "atlanticcod haddock stripedbass blackseabass summerflounder"

foreach s of local species {

    *---------------------------------------------------------------------------
    * Load predictions and merge MRIP estimates
    *---------------------------------------------------------------------------

    use "$output_dir\rolling_validation_monthly.dta", clear

    rename cal_month month1
    rename alt_name prim1_common
    rename forecast_year year

    keep year model prim1_common month1 predicted_share predicted_trips

    merge m:1 year month1 prim1_common using ///
        "$output_dir\mrip_observed_share_uncertainty.dta", ///
        keepusing(observed_share_point observed_share_boot_mean ///
                  observed_share_lb observed_share_ub ///
                  observed_trips_point observed_trips_boot_mean ///
                  observed_trips_lb observed_trips_ub) ///
        keep(1 3) nogen

    * Restrict to forecast years and current species
    keep if year >= 2020
    keep if prim1_common == "`s'"

    *---------------------------------------------------------------------------
    * Labels
    *---------------------------------------------------------------------------

    label define month_lbl ///
        1 "Jan" 2 "Feb" 3 "Mar" 4 "Apr" ///
        5 "May" 6 "Jun" 7 "Jul" 8 "Aug" ///
        9 "Sep" 10 "Oct" 11 "Nov" 12 "Dec", replace

    label values month1 month_lbl

    gen str20 species_label = ""
    replace species_label = "Atlantic cod"     if prim1_common == "atlanticcod"
    replace species_label = "Haddock"          if prim1_common == "haddock"
    replace species_label = "Striped bass"     if prim1_common == "stripedbass"
    replace species_label = "Black sea bass"   if prim1_common == "blackseabass"
    replace species_label = "Summer flounder"  if prim1_common == "summerflounder"

    gen str12 panel_year = string(year)

    *---------------------------------------------------------------------------
    * Give each model a consistent horizontal offset
    *---------------------------------------------------------------------------

    egen int model_order = group(model), label

    quietly summarize model_order
    local nmodels = r(max)

    * Spread prediction markers across approximately 0.32 month units
    local spacing = cond(`nmodels' > 1, 0.32/(`nmodels' - 1), 0)

    gen double month_plot = month1 + ///
        (model_order - (`nmodels' + 1)/2)*`spacing'

    * Plot observed MRIP estimate only once for each year/month/species
    egen byte cell_tag = tag(year month1 prim1_common)

    format observed_share* predicted_share* %9.4f
    format observed_trips* predicted_trips* %15.0fc

    sort year month1 prim1_common model

    *---------------------------------------------------------------------------
    * Create separate predicted-share variable for each model
    *---------------------------------------------------------------------------

    tabulate model model_order, missing

    separate predicted_share, by(model_order) generate(pred_model_)
	
    label variable pred_model_1 "M1: monthly open effects"
    label variable pred_model_2 "M2: monthly open + state + mode effects"
    label variable pred_model_3 "M3: monthly open + month effects"
    label variable pred_model_4 "M4: monthly open + month + state + mode effects"

    *---------------------------------------------------------------------------
    * Plot
    *---------------------------------------------------------------------------

    twoway ///
        (scatter pred_model_1 month_plot, ///
            mcolor(navy) ///
            msize(vsmall)) ///
        (scatter pred_model_2 month_plot, ///
            mcolor(maroon) ///
            msize(vsmall)) ///
        (scatter pred_model_3 month_plot, ///
            mcolor(forest_green) ///
            msize(vsmall)) ///
        (scatter pred_model_4 month_plot, ///
            mcolor(dkorange) ///
            msize(vsmall)) ///
		(rcap observed_share_lb observed_share_ub month1 if cell_tag, ///
            lcolor(gs6%70) ///
            lwidth(thin)) ///
        (scatter observed_share_boot_mean month1 if cell_tag, ///
            mcolor(black) ///
            msize(vsmall)), ///
        by(panel_year, ///
            cols(3) ///
            note("") ///
            title("`=species_label[1]'")      legend( ///
            position(6) ///
            span)) ///
    legend( ///
        order( ///
            1 "M1: monthly open effects" ///
            2 "M2: monthly open + state + mode effects" ///
            3 "M3: monthly open + month effects" ///
            4 "M4: monthly open + month + state + mode effects" ///
            5 "Observed MRIP bootstrap mean" ///
            6 "95% bootstrap interval") ///
        rows(2) ///
        colfirst ///
        size(vsmall)) /// ) ///
        xlabel(1(1)12, ///
            valuelabel ///
            labsize(small)) ///
        xtitle("Month", size(small)) ///
        ytitle("Share of total directed trips", size(small)) ///
        ylabel(, ///
            angle(horizontal) ///
            format(%4.2f)) ///
        graphregion(color(white)) ///
        plotregion(color(white)) ///
        name(`s'_shares, replace)
}
	
	
*===============================================================================
* 1. COMBINE COD AND HADDOCK WITHIN EACH BOOTSTRAP REPLICATE
*===============================================================================
gr drop _all

use "$output_dir\mrip_observed_share_bootstrap_draws.dta", clear

keep if inlist(prim1_common, "atlanticcod", "haddock")

* Sum cod and haddock within each replicate.
collapse ///
    (sum) observed_share observed_trips, ///
    by(replicate year month1)

gen str20 prim1_common = "cod_haddock"
	
* Calculate percentiles from the combined replicate distribution.
bysort year month1: egen double observed_share_lb = ///
    pctile(observed_share), p(2.5)

bysort year month1: egen double observed_share_ub = ///
    pctile(observed_share), p(97.5)

bysort year month1: egen double observed_trips_lb = ///
    pctile(observed_trips), p(2.5)

bysort year month1: egen double observed_trips_ub = ///
    pctile(observed_trips), p(97.5)

collapse ///
    (mean) observed_share_boot_mean=observed_share ///
           observed_trips_boot_mean=observed_trips ///
    (sd)   observed_share_se=observed_share ///
           observed_trips_se=observed_trips ///
    (firstnm) observed_share_lb observed_share_ub ///
              observed_trips_lb observed_trips_ub, ///
    by(year month1)

tempfile combined_bootstrap_uncertainty
save `combined_bootstrap_uncertainty', replace

*===============================================================================
* 2. COMBINE ORIGINAL COD AND HADDOCK POINT ESTIMATES
*===============================================================================

use "$output_dir\mrip_observed_share_uncertainty.dta", clear

keep if inlist(prim1_common, "atlanticcod", "haddock")

collapse ///
    (sum) observed_share_point observed_trips_point, ///
    by(year month1)

merge 1:1 year month1 using `combined_bootstrap_uncertainty', ///
    assert(match) nogen

gen str20 prim1_common = "cod_haddock"

order year month1 prim1_common ///
    observed_trips_point observed_trips_se ///
    observed_trips_lb observed_trips_ub ///
    observed_share_point observed_share_se ///
    observed_share_lb observed_share_ub ///
    observed_trips_boot_mean observed_share_boot_mean

format observed_trips* %15.0fc
format observed_share* %9.4f

sort year month1
compress

tempfile combined_observed
save `combined_observed', replace

save "$output_dir\mrip_cod_haddock_share_uncertainty.dta", replace

*===============================================================================
* 3. COMBINE COD AND HADDOCK PREDICTIONS
*===============================================================================

use "$output_dir\rolling_validation_monthly.dta", clear

rename cal_month month1
rename alt_name prim1_common
rename forecast_year year

keep year model prim1_common month1 predicted_share predicted_trips
keep if inlist(prim1_common, "atlanticcod", "haddock")

* Sum predicted cod and haddock trips and shares within each model.
collapse ///
    (sum) predicted_share predicted_trips, ///
    by(year month1 model)
gen str20 prim1_common = "cod_haddock"

merge m:1 year month1 prim1_common using `combined_observed', ///
    keep(1 3) nogen
	
mvencode observed*, mv(0) override

keep if year>=2020

*===============================================================================
* 4. PREPARE PLOTTING VARIABLES
*===============================================================================

label define month_lbl ///
    1 "Jan" 2 "Feb" 3 "Mar" 4 "Apr" ///
    5 "May" 6 "Jun" 7 "Jul" 8 "Aug" ///
    9 "Sep" 10 "Oct" 11 "Nov" 12 "Dec", replace

label values month1 month_lbl

gen str20 species_label = "Cod and haddock"
gen str12 panel_year = string(year)

* Assign model numbers and consistent horizontal offsets.
egen int model_order = group(model), label

quietly summarize model_order
local nmodels = r(max)
local spacing = cond(`nmodels'>1, 0.32/(`nmodels'-1), 0)

gen double month_plot = month1 + ///
    (model_order - (`nmodels'+1)/2)*`spacing'

* Plot the observed point and interval only once per year-month.
egen byte cell_tag = tag(year month1)

format observed_share* predicted_share* %9.4f
format observed_trips* predicted_trips* %15.0fc

sort year month1 model

tabulate model model_order, missing

capture drop pred_model_*
separate predicted_share, by(model_order) generate(pred_model_)

	
    label variable pred_model_1 "M1: monthly open effects"
    label variable pred_model_2 "M2: monthly open + state + mode effects"
    label variable pred_model_3 "M3: monthly open + month effects"
    label variable pred_model_4 "M4: monthly open + month + state + mode effects"

*===============================================================================
* 5. PLOT COMBINED COD AND HADDOCK SHARE
*===============================================================================

twoway ///
    (scatter pred_model_1 month_plot, ///
        mcolor(navy) ///
        msize(vsmall)) ///
    (scatter pred_model_2 month_plot, ///
        mcolor(maroon) ///
        msize(vsmall)) ///
    (scatter pred_model_3 month_plot, ///
        mcolor(forest_green) ///
        msize(vsmall)) ///
    (scatter pred_model_4 month_plot, ///
        mcolor(dkorange) ///
        msize(vsmall)) ///
    (scatter observed_share_point month1 if cell_tag, ///
        mcolor(black) ///
        msymbol(D) ///
        msize(vsmall)) ///
    (rcap observed_share_lb observed_share_ub month1 if cell_tag, ///
        lcolor(gs6%70) ///
        lwidth(medthick)), ///
    by(panel_year, ///
        cols(3) ///
        note("") ///
        title("Combined cod and haddock share", size(medium)) ///
        legend( ///
            position(6) ///
            span)) ///
    legend( ///
        order( ///
            1 "M1: monthly open effects" ///
            2 "M2: monthly open + state + mode effects" ///
            3 "M3: monthly open + month effects" ///
            4 "M4: monthly open + month + state + mode effects" ///
            5 "Observed MRIP bootstrap mean" ///
            6 "95% bootstrap interval") ///
        rows(2) ///
        colfirst ///
        size(vsmall)) ///
    xlabel(1(1)12, ///
        valuelabel ///
        labsize(small)) ///
    xtitle("Month", size(small)) ///
    ytitle("Share of total directed trips", size(small)) ///
    ylabel(, ///
        angle(horizontal) ///
        format(%4.2f)) ///
    graphregion(color(white)) ///
    plotregion(color(white)) ///
    name(cod_hadd_shares, replace)
	
	
	
	
	
	
*******TRIPS

*===============================================================================
* MONTHLY PREDICTIONS VERSUS MRIP BOOTSTRAP UNCERTAINTY
*===============================================================================
local species "atlanticcod haddock stripedbass blackseabass summerflounder"
foreach s of local species{
use "$output_dir\rolling_validation_monthly.dta", clear

rename cal_month month1
rename alt_name prim1_common
rename forecast_year year

keep year model prim1_common month1 predicted_share predicted_trips

merge m:1 year month1 prim1_common using ///
    "$output_dir\mrip_observed_share_uncertainty.dta", ///
    keepusing(observed_share_point observed_share_boot_mean ///
              observed_share_lb observed_share_ub ///
              observed_trips_point observed_trips_boot_mean observed_trips_lb observed_trips_ub) ///
    keep(match) nogen

keep if year>=2020

* Select species to plot.
*keep if inlist(prim1_common, "atlanticcod", "haddock", "stripedbass")
*keep if inlist(prim1_common, "haddock")
keep if inlist(prim1_common, "`s'")


*-------------------------------------------------------------------------------
* Labels
*-------------------------------------------------------------------------------

label define month_lbl ///
    1 "Jan" 2 "Feb" 3 "Mar" 4 "Apr" ///
    5 "May" 6 "Jun" 7 "Jul" 8 "Aug" ///
    9 "Sep" 10 "Oct" 11 "Nov" 12 "Dec", replace

label values month1 month_lbl

gen str20 species_label = ""
replace species_label = "Atlantic cod" if prim1_common=="atlanticcod"
replace species_label = "Haddock"      if prim1_common=="haddock"
replace species_label = "Striped bass" if prim1_common=="stripedbass"
replace species_label = "Black sea bass" if prim1_common=="blackseabass"
replace species_label = "Summer flounder" if prim1_common=="summerflounder"

gen str12 panel_year = string(year)


*-------------------------------------------------------------------------------
* Give each model a consistent horizontal offset
*-------------------------------------------------------------------------------

egen int model_order = group(model), label

quietly summarize model_order
local nmodels = r(max)

* Spread all prediction markers across a total width of approximately 0.32.
local spacing = cond(`nmodels'>1, 0.32/(`nmodels'-1), 0)

gen double month_plot = month1 + ///
    (model_order - (`nmodels'+1)/2)*`spacing'

* Plot the observed point and interval only once per cell.
egen byte cell_tag = tag(year month1 prim1_common)

format observed_share* predicted_share* %9.4f
format observed_trips* predicted_trips* %15.0fc

sort year month1 prim1_common model
levelsof model, local(models)

local model_colors "navy maroon forest_green dkorange purple teal cranberry brown"

tabulate model model_order, missing
capture drop pred_model_*

separate predicted_trips, by(model_order) generate(pred_model_)

describe pred_model_*

capture drop pred_model_*

separate predicted_trips, by(model_order) generate(pred_model_)

describe pred_model_*

    label variable pred_model_1 "M1: monthly open effects"
    label variable pred_model_2 "M2: monthly open + state + mode effects"
    label variable pred_model_3 "M3: monthly open + month effects"
    label variable pred_model_4 "M4: monthly open + month + state + mode effects"


twoway ///
    (scatter pred_model_1 month_plot, ///
        mcolor(navy) ///
        msize(vsmall)) ///
    (scatter pred_model_2 month_plot, ///
        mcolor(maroon) ///
        msize(vsmall)) ///
    (scatter pred_model_3 month_plot, ///
        mcolor(forest_green) ///
        msize(vsmall)) ///
    (scatter pred_model_4 month_plot, ///
        mcolor(dkorange) ///
        msize(vsmall)) ///
    (scatter observed_trips_boot_mean month1 if cell_tag, ///
        mcolor(black) ///
        msize(vsmall)) ///
    (rcap observed_trips_lb observed_trips_ub month1 if cell_tag, ///
        lcolor(gs6%70) ///
        lwidth(medthick)), ///
    by(species_label panel_year, ///
        cols(3) ///
        note("") ///
        legend( ///
            position(6) ///
            span)) ///
    legend( ///
        order( ///
            1 "M1: monthly open effects" ///
            2 "M2: monthly open + state + mode effects" ///
            3 "M3: monthly open + month effects" ///
            4 "M4: monthly open + month + state + mode effects" ///
            5 "Observed MRIP bootstrap mean" ///
            6 "Observed MRIP 95% bootstrap interval") ///
        rows(2) ///
        colfirst ///
        size(vsmall)) ///
    xlabel(1(1)12, ///
        valuelabel ///
        labsize(small)) ///
    xtitle("Month", size(small)) ///
    ytitle("Number of trips",  size(small)) ///
    ylabel(#6, ///
        angle(horizontal) ///
        labsize(small) format(%12.0fc)) ///
    graphregion(color(white)) ///
    plotregion(color(white)) ///
    name(`s'_trips, replace)
}	
	
	
*===============================================================================
* 1. COMBINE COD AND HADDOCK WITHIN EACH BOOTSTRAP REPLICATE
*===============================================================================

use "$output_dir\mrip_observed_share_bootstrap_draws.dta", clear

keep if inlist(prim1_common, "atlanticcod", "haddock")

* Sum cod and haddock within each replicate.
collapse ///
    (sum) observed_share observed_trips, ///
    by(replicate year month1)

* Calculate percentiles from the combined replicate distribution.
bysort year month1: egen double observed_share_lb = ///
    pctile(observed_share), p(2.5)

bysort year month1: egen double observed_share_ub = ///
    pctile(observed_share), p(97.5)

bysort year month1: egen double observed_trips_lb = ///
    pctile(observed_trips), p(2.5)

bysort year month1: egen double observed_trips_ub = ///
    pctile(observed_trips), p(97.5)

collapse ///
    (mean) observed_share_boot_mean=observed_share ///
           observed_trips_boot_mean=observed_trips ///
    (sd)   observed_share_se=observed_share ///
           observed_trips_se=observed_trips ///
    (firstnm) observed_share_lb observed_share_ub ///
              observed_trips_lb observed_trips_ub, ///
    by(year month1)

tempfile combined_bootstrap_uncertainty
save `combined_bootstrap_uncertainty', replace

*===============================================================================
* 2. COMBINE ORIGINAL COD AND HADDOCK POINT ESTIMATES
*===============================================================================

use "$output_dir\mrip_observed_share_uncertainty.dta", clear

keep if inlist(prim1_common, "atlanticcod", "haddock")

collapse ///
    (sum) observed_share_point observed_trips_point, ///
    by(year month1)

merge 1:1 year month1 using `combined_bootstrap_uncertainty', ///
    assert(match) nogen

gen str20 prim1_common = "cod_haddock"

order year month1 prim1_common ///
    observed_trips_point observed_trips_se ///
    observed_trips_lb observed_trips_ub ///
    observed_share_point observed_share_se ///
    observed_share_lb observed_share_ub ///
    observed_trips_boot_mean observed_share_boot_mean

format observed_trips* %15.0fc
format observed_share* %9.4f

sort year month1
compress

tempfile combined_observed
save `combined_observed', replace

save "$output_dir\mrip_cod_haddock_share_uncertainty.dta", replace

*===============================================================================
* 3. COMBINE COD AND HADDOCK PREDICTIONS
*===============================================================================

use "$output_dir\rolling_validation_monthly.dta", clear

rename cal_month month1
rename alt_name prim1_common
rename forecast_year year

keep year model prim1_common month1 predicted_share predicted_trips
keep if inlist(prim1_common, "atlanticcod", "haddock")

* Sum predicted cod and haddock trips and shares within each model.
collapse ///
    (sum) predicted_share predicted_trips, ///
    by(year month1 model)

merge m:1 year month1 using `combined_observed', ///
    keep(match) nogen

keep if year>=2020

*===============================================================================
* 4. PREPARE PLOTTING VARIABLES
*===============================================================================

label define month_lbl ///
    1 "Jan" 2 "Feb" 3 "Mar" 4 "Apr" ///
    5 "May" 6 "Jun" 7 "Jul" 8 "Aug" ///
    9 "Sep" 10 "Oct" 11 "Nov" 12 "Dec", replace

label values month1 month_lbl

gen str20 species_label = "Cod and haddock"
gen str12 panel_year = string(year)

* Assign model numbers and consistent horizontal offsets.
egen int model_order = group(model), label

quietly summarize model_order
local nmodels = r(max)
local spacing = cond(`nmodels'>1, 0.32/(`nmodels'-1), 0)

gen double month_plot = month1 + ///
    (model_order - (`nmodels'+1)/2)*`spacing'

* Plot the observed point and interval only once per year-month.
egen byte cell_tag = tag(year month1)

format observed_share* predicted_share* %9.4f
format observed_trips* predicted_trips* %15.0fc

sort year month1 model

tabulate model model_order, missing

capture drop pred_model_*
separate predicted_trips, by(model_order) generate(pred_model_)

    label variable pred_model_1 "M1: monthly open effects"
    label variable pred_model_2 "M2: monthly open + state + mode effects"
    label variable pred_model_3 "M3: monthly open + month effects"
    label variable pred_model_4 "M4: monthly open + month + state + mode effects"

*===============================================================================
* 5. PLOT COMBINED COD AND HADDOCK SHARE
*===============================================================================
twoway ///
    (scatter pred_model_1 month_plot, ///
        mcolor(navy) ///
        msize(vsmall)) ///
    (scatter pred_model_2 month_plot, ///
        mcolor(maroon) ///
        msize(vsmall)) ///
    (scatter pred_model_3 month_plot, ///
        mcolor(forest_green) ///
        msize(vsmall)) ///
    (scatter pred_model_4 month_plot, ///
        mcolor(dkorange) ///
        msize(vsmall)) ///
    (scatter observed_trips_boot_mean month1 if cell_tag, ///
        mcolor(black) ///
        msize(vsmall)) ///
    (rcap observed_trips_lb observed_trips_ub month1 if cell_tag, ///
        lcolor(gs6%70) ///
        lwidth(medthick)), ///
    by(panel_year, ///
        cols(3) ///
        note("") ///
        title("Combined cod and haddock trips", size(medium)) ///
        legend( ///
            position(6) ///
            span)) ///
    legend( ///
        order( ///
            1 "M1: monthly open effects" ///
            2 "M2: monthly open + state + mode effects" ///
            3 "M3: monthly open + month effects" ///
            4 "M4: monthly open + month + state + mode effects" ///
            5 "Observed MRIP bootstrap mean" ///
            6 "Observed MRIP 95% bootstrap interval") ///
        rows(2) ///
        colfirst ///
        size(vsmall)) ///
    xlabel(1(1)12, ///
        valuelabel ///
        labsize(small)) ///
    xtitle("Month",  size(small)) ///
    ytitle("Number of trips", size(small)) ///
    ylabel(#6, ///
        angle(horizontal) ///
        labsize(small) format(%12.0fc)) ///
    graphregion(color(white)) ///
    plotregion(color(white)) ///
    name(cod_haddock_trips, replace)

