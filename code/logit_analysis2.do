global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

set seed 03211990

capture mkdir "$output_dir\validation_models"

*===============================================================================
* A. BUILD FULL 15-ALTERNATIVE MASTER DATASET
*===============================================================================

* Regulations
use "$input_dir\daily_rec_regulations_2010_2025.dta", clear
drop state_mode state_mode2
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
*sample 10000, count

* Full choice set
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

* Predicted trip cost
estimates use "$output_dir\trip_cost_model.ster"
predict double predicted_cost, mu
gen double predicted_cost100=predicted_cost/100

* Catch availability
merge m:1 date alt_name mode using "$output_dir\availability.dta", keep(1 3) nogen

* Calendar variables
gen byte cal_month=month(date)
gen byte cal_day=day(date)

* Nest structure 13
gen byte species_group12=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group12=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group12=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group12=4 if inlist(alt_name,  "stripedbass", "bluefish", "littletunny", "tuna")
replace species_group12=5 if inlist(alt_name,  "blueshark", "shortfinmako")

gen byte species_group13=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group13=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group13=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group13=4 if inlist(alt_name, "stripedbass", "bluefish", "tuna")
replace species_group13=5 if inlist(alt_name, "blueshark", "shortfinmako", "littletunny")
assert !missing(species_group13)

* Nest structure 17
gen species_group17=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group17=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group17=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group17=4 if inlist(alt_name,  "stripedbass", "bluefish",  "littletunny")
replace species_group17=5 if inlist(alt_name,  "blueshark")
replace species_group17=6 if inlist(alt_name,  "shortfinmako")
replace species_group17=7 if inlist(alt_name,  "tuna")

* Generate every potential species-specific open variable
levelsof alt_name, local(all_species)

foreach s of local all_species {
    gen byte open_`s'=open*(alt_name=="`s'")
}

* Generate every potential cod x month open variable
forvalues m=1/12 {
    gen byte open_atlanticcod_mnth`m'=open*(alt_name=="atlanticcod" & cal_month==`m')
}

* Survey declaration
svyset psu_id [pweight=wp_int], strata(strat_id) singleunit(certainty)

* Basic QC
assert !missing(open, predicted_cost100)
bysort group alt: assert _N==1
bysort group: assert _N==15

*-------------------------------------------------------------------------------
* FIX ONE RANDOM 7-ALTERNATIVE ESTIMATION SAMPLE
* chosen alternative + 6 randomly selected nonchosen alternatives
*-------------------------------------------------------------------------------

gen double rand_alt=runiform()
bysort group choice (rand_alt): gen byte rank_nonchosen=_n if choice==0
gen byte sample7=(choice==1 | rank_nonchosen<=6)

bysort group: egen byte n_sample7=total(sample7)
assert n_sample7==7
drop n_sample7

compress
save "$output_dir\choice_data_master15.dta", replace




* screener
capture program drop screen_species_month_open

program define screen_species_month_open, rclass

    version 17

    syntax, SPECIES(varname string) MONTH(varname numeric) OPEN(varname numeric) ///
        [MINREGS(integer 2) MINCASES(integer 50) MINCHOICES(integer 3) MINNONCHOICES(integer 5)]

    local open_vars
    local open_species_list
    local open_month_list

    * Identify unique regulatory records so repeated choice observations do not
    * artificially inflate the amount of regulatory variation.
    tempvar regulatory_record
    egen byte `regulatory_record'=tag(`species' `month' state mode date `open') if !missing(`open')

    levelsof `species', local(species_values)

    foreach s of local species_values {

        levelsof `month' if `species'=="`s'" & !missing(`open'), local(month_values)

        foreach m of local month_values {

            * Number of unique open and closed regulatory records
            quietly count if `species'=="`s'" & `month'==`m' & `open'==1 & `regulatory_record'==1
            local n_open_regs=r(N)

            quietly count if `species'=="`s'" & `month'==`m' & `open'==0 & `regulatory_record'==1
            local n_closed_regs=r(N)

            * Number of sampled choice occasions under each status
            quietly count if `species'=="`s'" & `month'==`m' & `open'==1
            local n_open_cases=r(N)

            quietly count if `species'=="`s'" & `month'==`m' & `open'==0
            local n_closed_cases=r(N)

            * Chosen and nonchosen observations under each status
            quietly count if `species'=="`s'" & `month'==`m' & `open'==1 & choice==1
            local n_open_choices=r(N)

            quietly count if `species'=="`s'" & `month'==`m' & `open'==0 & choice==1
            local n_closed_choices=r(N)

            local n_open_nonchoices=`n_open_cases'-`n_open_choices'
            local n_closed_nonchoices=`n_closed_cases'-`n_closed_choices'

            * Require regulatory variation and behavioral support in both states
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

                di as result "`newvar' included: open/closed regulations=" ///
                    `n_open_regs' "/" `n_closed_regs' ///
                    "; cases=" `n_open_cases' "/" `n_closed_cases' ///
                    "; choices=" `n_open_choices' "/" `n_closed_choices'
            }
            else {
                di as text "`s', month `m' excluded: open/closed regulations=" ///
                    `n_open_regs' "/" `n_closed_regs' ///
                    "; cases=" `n_open_cases' "/" `n_closed_cases' ///
                    "; choices=" `n_open_choices' "/" `n_closed_choices'
            }
        }
    }

    return local varlist "`open_vars'"
    return local specieslist "`open_species_list'"
    return local monthlist "`open_month_list'"

end

*===============================================================================
* B. ROLLING-ORIGIN VALIDATION: 2017-2025
*===============================================================================

clear

tempfile species_results
save `species_results', emptyok replace

tempname postfit postval

postfile `postfit' int(forecast_year training_end) str3 model ///
    byte converged double(ll k ncases aic bic) ///
    using "$output_dir\rolling_model_fit.dta", replace

postfile `postval' int(forecast_year training_end) str3 model ///
    double(logloss brier top1_accuracy mean_pchosen mae_share rmse_share tvd wape_trip) ///
    using "$output_dir\rolling_validation_overall.dta", replace


*forvalues forecast_year=2017/2025 {
local forecast_year 2025
    local cutoff=`forecast_year'-1

    di as text "=============================================================="
    di as text " Training through `cutoff' -> Forecasting `forecast_year'"
    di as text "=============================================================="

    *===========================================================================
    * 1. DETERMINE WHICH OPEN EFFECTS ARE IDENTIFIED USING TRAINING DATA ONLY
    *===========================================================================

    use "$output_dir\choice_data_master15.dta", clear
    keep if year<=`cutoff'

*===============================================================================
* IDENTIFY REGULATORY EFFECTS USING ALL TRAINING-SAMPLE VARIATION
*===============================================================================

local open_species
local open_cod

* Use one observation per regulatory record. The choice data repeat each
* state-mode-date-species regulation for every sampled trip on that date.
preserve
    keep alt_name state mode date year cal_month open
    duplicates drop

    tempfile regulatory_support
    save `regulatory_support', replace
restore

*-------------------------------------------------------------------------------
* Species-specific opening effects, except cod
*-------------------------------------------------------------------------------

foreach s of local all_species {

    if "`s'"!="atlanticcod" {

        preserve
            use `regulatory_support', clear
            keep if alt_name=="`s'"

            quietly summarize open, meanonly
            local regulation_varies=(r(min)==0 & r(max)==1)

            quietly count if open==0
            local nclosed_regs=r(N)

            quietly count if open==1
            local nopen_regs=r(N)
        restore

        quietly count if alt_name=="`s'" & open==0 & choice==1
        local nclosed_choices=r(N)

        quietly count if alt_name=="`s'" & open==1 & choice==1
        local nopen_choices=r(N)

        if `regulation_varies' & `nclosed_choices'>=2 & `nopen_choices'>=2 {
            local open_species `open_species' open_`s'

            di as result "`s' included: open regulations=`nopen_regs'; " ///
                "closed regulations=`nclosed_regs'; open choices=`nopen_choices'; " ///
                "closed choices=`nclosed_choices'"
        }
        else {
            di as text "`s' excluded: open regulations=`nopen_regs'; " ///
                "closed regulations=`nclosed_regs'; open choices=`nopen_choices'; " ///
                "closed choices=`nclosed_choices'"
        }
    }
}

*-------------------------------------------------------------------------------
* Cod opening effects allowed to differ by calendar month
*-------------------------------------------------------------------------------

levelsof cal_month if alt_name=="atlanticcod", local(cod_months)

foreach m of local cod_months {

    preserve
        use `regulatory_support', clear
        keep if alt_name=="atlanticcod" & cal_month==`m'

        quietly summarize open, meanonly
        local regulation_varies=(r(min)==0 & r(max)==1)

        quietly count if open==0
        local nclosed_regs=r(N)

        quietly count if open==1
        local nopen_regs=r(N)
    restore

    quietly count if alt_name=="atlanticcod" & cal_month==`m' & ///
        open==0 & choice==1
    local nclosed_choices=r(N)

    quietly count if alt_name=="atlanticcod" & cal_month==`m' & ///
        open==1 & choice==1
    local nopen_choices=r(N)

    if `regulation_varies' & `nclosed_choices'>=1 & `nopen_choices'>=1 {
        local open_cod `open_cod' open_atlanticcod_mnth`m'

        di as result "Cod month `m' included: open regulations=`nopen_regs'; " ///
            "closed regulations=`nclosed_regs'; open choices=`nopen_choices'; " ///
            "closed choices=`nclosed_choices'"
    }
    else {
        di as text "Cod month `m' excluded: open regulations=`nopen_regs'; " ///
            "closed regulations=`nclosed_regs'; open choices=`nopen_choices'; " ///
            "closed choices=`nclosed_choices'"
    }
}

    *===========================================================================
    * 2. ESTIMATE BOTH MODELS ON  TRAINING SAMPLE
    *===========================================================================


    egen byte tag_case=tag(group)
    quietly count if tag_case
    local ncases=r(N)
    drop tag_case

	capture confirm numeric variable state
if _rc {
    encode state, gen(state_id)
}
else {
    clonevar state_id=state
}

clonevar mode_id=mode

capture program drop screen_alt_interactions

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


screen_alt_interactions, cell(cal_month) prefix(am) ///
    mincases(50) minchoices(5) minnonchoices(5)

local altmonth_vars  `r(varlist)'
local altmonth_alts  `r(altlist)'
local altmonth_cells `r(celllist)'
local altmonth_bases `r(baselist)'

di as result "Selected alternative-month controls:"
di as result "`altmonth_vars'"

screen_alt_interactions, cell(state_id) prefix(ast) ///
    mincases(100) minchoices(10) minnonchoices(10)

local altstate_vars  `r(varlist)'
local altstate_alts  `r(altlist)'
local altstate_cells `r(celllist)'


screen_alt_interactions, cell(mode_id) prefix(ad) ///
    mincases(100) minchoices(10) minnonchoices(10)

local altmode_vars  `r(varlist)'
local altmode_alts  `r(altlist)'
local altmode_cells `r(celllist)'


local preference_controls `altmonth_vars' ///
                          `altyear_vars' ///
                          `altmode_vars' ///
                          `altstate_vars'
						  
						  
local model_vars `open_species' `open_cod' ///
    catch_avail_14d predicted_cost100 /// 
    `altstate_vars' `altmonth_vars'

	capture noisily asclogit choice `model_vars' [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster psu_id)
	
	
local preference_controls i.alt#i.cal_month ///
                          i.alt#i.year ///
                          i.alt#i.mode_id

local model_vars `open_species' `open_cod' ///
                 catch_avail_14d predicted_cost100 
    *---------------------------------------------------------------------------
    * MNL
    *---------------------------------------------------------------------------

asclogit choice `open_species' `open_cod' ///
    catch_avail_14d predicted_cost100 [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster psu_id)

estimates store m1_basic
		
asclogit choice `open_species' `open_cod' ///
    catch_avail_14d predicted_cost100 ///
    i.alt#i.cal_month [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster psu_id)

estimates store m2_altmonth		
		
asclogit choice `open_species' `open_cod' ///
    catch_avail_14d predicted_cost100 ///
    i.alt#i.cal_month ///
    i.alt#i.mode_id [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster psu_id)

estimates store m3_preferences		

asclogit choice `open_species' `open_cod' ///
    catch_avail_14d predicted_cost100 ///
    i.alt#i.cal_month ///
    i.alt#i.mode_id ///
    i.alt#i.state_id [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster psu_id)

estimates store m5_state_alt


estimates table m1_basic m2_altmonth m3_preferences ///
     m5_state_alt, ///
    keep(open_stripedbass open_blackseabass open_haddock ///
         open_scup open_summerflounder) ///
    b(%9.3f) se(%9.3f) stats(N ll)

    local mnl_ok=(_rc==0)

    if `mnl_ok' {

        local conv=e(converged)
        local ll=e(ll)
        local k=e(rank)
        local aic=-2*`ll'+2*`k'
        local bic=-2*`ll'+ln(`ncases')*`k'

        estimates save "$output_dir\validation_models\mnl_train2010_`cutoff'.ster", replace

        post `postfit' (`forecast_year') (`cutoff') ("MNL") ///
            (`conv') (`ll') (`k') (`ncases') (`aic') (`bic')
    }
    else {
        di as error "MNL FAILED for forecast year `forecast_year'"
        post `postfit' (`forecast_year') (`cutoff') ("MNL") ///
            (0) (.) (.) (`ncases') (.) (.)
    }

    *---------------------------------------------------------------------------
    * NL
    *---------------------------------------------------------------------------

    capture noisily nlogit choice `model_vars' [pweight=wp_int] ///
        || species_group17: || alt:, case(group) vce(cluster psu_id)

    local nl_ok=(_rc==0)

    if `nl_ok' {

        local conv=e(converged)
        local ll=e(ll)
        local k=e(rank)
        local aic=-2*`ll'+2*`k'
        local bic=-2*`ll'+ln(`ncases')*`k'

        estimates save "$output_dir\validation_models\nl_train2010_`cutoff'.ster", replace

        post `postfit' (`forecast_year') (`cutoff') ("NL") ///
            (`conv') (`ll') (`k') (`ncases') (`aic') (`bic')
    }
    else {
        di as error "NL FAILED for forecast year `forecast_year'"
        post `postfit' (`forecast_year') (`cutoff') ("NL") ///
            (0) (.) (.) (`ncases') (.) (.)
    }


    *===========================================================================
    * 3. BUILD PRIOR-YEAR AVAILABILITY LOOKUPS
    *===========================================================================

    use "$output_dir\choice_data_master15.dta", clear
    keep if year==`cutoff'

    * Daily seasonal profile
    preserve
    collapse (mean) avail_lag_day=catch_avail_14d, by(alt_name mode cal_month cal_day)
    tempfile avail_day
    save `avail_day', replace
    restore

    * Monthly fallback
    preserve
    collapse (mean) avail_lag_month=catch_avail_14d, by(alt_name mode cal_month)
    tempfile avail_month
    save `avail_month', replace
    restore

    * Annual fallback
    collapse (mean) avail_lag_year=catch_avail_14d, by(alt_name mode)
    tempfile avail_year
    save `avail_year', replace


    *===========================================================================
    * 4. BUILD FULL-15 FORECAST-YEAR DATA
    *===========================================================================

    use "$output_dir\choice_data_master15.dta", clear
    keep if year==`forecast_year'

    bysort group: assert _N==15
    bysort group: egen byte nchoice_check=total(choice)
    assert nchoice_check==1
    drop nchoice_check

    * Freeze catch availability at most recent training-year conditions
    drop catch_avail_14d

    merge m:1 alt_name mode cal_month cal_day using `avail_day', keep(master match) nogen
    gen double catch_avail_14d=avail_lag_day
    drop avail_lag_day

    merge m:1 alt_name mode cal_month using `avail_month', keep(master match) nogen
    replace catch_avail_14d=avail_lag_month if missing(catch_avail_14d)
    drop avail_lag_month

    merge m:1 alt_name mode using `avail_year', keep(master match) nogen
    replace catch_avail_14d=avail_lag_year if missing(catch_avail_14d)
    drop avail_lag_year

    count if missing(catch_avail_14d)
    if r(N)>0 {
        di as error "WARNING: " r(N) " forecast rows still missing lagged availability"
    }

    tempfile forecast_full15
    save `forecast_full15', replace


    *===========================================================================
    * 5. MNL FULL-15 FORECAST
    *===========================================================================

    if `mnl_ok' {

        use `forecast_full15', clear

        estimates use "$output_dir\validation_models\mnl_train2010_`cutoff'.ster"

        capture noisily predict double phat, pr

        if _rc==0 {

            * Probability check
            bysort group: egen double psum=total(phat)
            quietly summarize psum, meanonly
            di as result "MNL probability sum range: " r(min) " - " r(max)
            assert abs(psum-1)<1e-6
            drop psum

            *-------------------------------------------------------------------
            * Individual/case-level validation metrics
            *-------------------------------------------------------------------

            gen double logloss_i=-ln(phat) if choice==1
            gen double w_logloss=wp_int*logloss_i if choice==1
            gen double w_choice=wp_int if choice==1

            egen double total_wll=total(w_logloss)
            egen double total_wc=total(w_choice)

            quietly summarize total_wll, meanonly
            local totwll=r(mean)
            quietly summarize total_wc, meanonly
            local totwc=r(mean)

            local logloss=`totwll'/`totwc'

            * Mean probability assigned to chosen alternative
            gen double wpchosen=wp_int*phat if choice==1
            egen double total_wpchosen=total(wpchosen)

            quietly summarize total_wpchosen, meanonly
            local totwpchosen=r(mean)
            local mean_pchosen=`totwpchosen'/`totwc'

            * Multiclass Brier score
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

            * Top-choice accuracy
            bysort group: egen double pmax=max(phat)
            gen byte correct_top=(choice==1 & abs(phat-pmax)<1e-12)
            bysort group: egen byte correct_case=max(correct_top)

            gen double w_correct=wp_int*correct_case if case_tag
            egen double total_wcorrect=total(w_correct)

            quietly summarize total_wcorrect, meanonly
            local twcorrect=r(mean)
            local top1=`twcorrect'/`twc'

            *-------------------------------------------------------------------
            * Species totals + shares
            *-------------------------------------------------------------------

            gen double observed_trips=wp_int*choice
            gen double predicted_trips=wp_int*phat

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

            * Aggregate species-distribution scores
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
            di as error "MNL prediction failed for `forecast_year'"
        }
    }


    *===========================================================================
    * 6. NESTED-LOGIT FULL-15 FORECAST
    *===========================================================================

    if `nl_ok' {

        use `forecast_full15', clear

        estimates use "$output_dir\validation_models\nl_train2010_`cutoff'.ster"

        capture noisily predict double phat, pr hlevel(2)

        if _rc==0 {

            * Probability check
            bysort group: egen double psum=total(phat)
            quietly summarize psum, meanonly
            di as result "NL probability sum range: " r(min) " - " r(max)
            assert abs(psum-1)<1e-6
            drop psum

            * Individual/case-level validation metrics
            gen double logloss_i=-ln(phat) if choice==1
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
            local totwpchosen=r(mean)
            local mean_pchosen=`totwpchosen'/`totwc'

            * Brier score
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

            * Top-choice accuracy
            bysort group: egen double pmax=max(phat)
            gen byte correct_top=(choice==1 & abs(phat-pmax)<1e-12)
            bysort group: egen byte correct_case=max(correct_top)

            gen double w_correct=wp_int*correct_case if case_tag
            egen double total_wcorrect=total(w_correct)

            quietly summarize total_wcorrect, meanonly
            local twcorrect=r(mean)
            local top1=`twcorrect'/`twc'

            * Species totals + shares
            gen double observed_trips=wp_int*choice
            gen double predicted_trips=wp_int*phat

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

            post `postval' (`forecast_year') (`cutoff') ("NL") ///
                (`logloss') (`brier') (`top1') (`mean_pchosen') ///
                (`mae_share') (`rmse_share') (`tvd') (`wape')

            gen int forecast_year=`forecast_year'
            gen int training_end=`cutoff'
            gen str3 model="NL"

            append using `species_results'
            save `species_results', replace
        }
        else {
            di as error "NL prediction failed for `forecast_year'"
        }
    }
}

postclose `postfit'
postclose `postval'

use `species_results', clear
sort forecast_year model alt_name
compress
save "$output_dir\rolling_validation_species.dta", replace


use "$output_dir\rolling_validation_overall.dta", clear
sort forecast_year model
format logloss brier mae_share rmse_share tvd %9.4f
format top1_accuracy mean_pchosen %9.3f
format wape_trip %9.1f
list, sepby(forecast_year) noobs

use "$output_dir\rolling_model_fit.dta", clear
sort forecast_year model
format ll aic bic %15.1fc
list, sepby(forecast_year) noobs


use "$output_dir\rolling_validation_species.dta", clear
format observed_trips predicted_trips %15.0fc
format observed_share predicted_share share_error %9.4f
format pct_trip_error %9.1f
sort forecast_year model alt_name
list forecast_year model alt_name observed_trips predicted_trips observed_share predicted_share pct_trip_error, ///
    sepby(forecast_year model) noobs
	
use "$output_dir\rolling_validation_species.dta", clear
gsort forecast_year -observed_share
keep if alt_name=="atlanticcod"

sort forecast_year model
*list forecast_year model observed_trips predicted_trips observed_share predicted_share share_error pct_trip_error, ///
    sepby(forecast_year) noobs
*list if forecast_year==2017
	
twoway ///
    (connected observed_share forecast_year if model=="MNL") ///
    (connected predicted_share forecast_year if model=="MNL") ///
    (connected predicted_share forecast_year if model=="NL"), ///
    ytitle("Share of primary-target trips") xtitle("Forecast year") ///
    legend(order(1 "Observed" 2 "MNL" 3 "Nested logit"))
	
* ------------------------------------------------------------------------------
* Load models
* ------------------------------------------------------------------------------

estimates clear
collect clear

estimates use "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data\nlogit_2024.ster"
estimates store nlogit_2024

* Load additional models here
* estimates use "C:\...\mlogit_2024.ster"
* estimates store mlogit_2024

* estimates use "C:\...\nlogit_other.ster"
* estimates store nlogit_other


* ------------------------------------------------------------------------------
* Create collection
* ------------------------------------------------------------------------------

collect create model_results

local models "nlogit_2024"

foreach m of local models {
    estimates restore `m'
    collect get _r_b _r_se _r_p, tags(model[`m'])
}

collect dims

collect layout (coleq#colname) (model#result[_r_b _r_se])

collect style cell result[_r_b _r_se], nformat(%9.3f)
collect style cell result[_r_se], sformat("(%s)")
collect style header result, level(hide)
collect preview

collect layout ///
    (colname[open_blackseabass open_haddock open_scup ///
             open_summerflounder open_winterflounder ///
             open_atlanticcod_mnth4 open_atlanticcod_mnth5 ///
             open_atlanticcod_mnth6 open_atlanticcod_mnth7 ///
             open_atlanticcod_mnth8 open_atlanticcod_mnth9 ///
             open_atlanticcod_mnth10 catch_avail_14d predicted_cost100]) ///
    (model#result[_r_b _r_se])
	
	
	
	*===============================================================================
* C. MONTHLY ROLLING-ORIGIN VALIDATION
*
* Uses already-estimated MNL and NL models.
* Does NOT re-estimate either model.
*
* Output:
*   rolling_validation_monthly.dta
*
* Unit of output:
*   forecast_year x model x cal_month x alt_name
*===============================================================================

clear

tempfile monthly_results
save `monthly_results', emptyok replace


forvalues forecast_year=2017/2025 {

    local cutoff=`forecast_year'-1

    di as text _newline "=============================================================="
    di as text " MONTHLY VALIDATION"
    di as text " Training through `cutoff' -> Forecasting `forecast_year'"
    di as text "=============================================================="


    *===========================================================================
    * 1. BUILD PRIOR-YEAR AVAILABILITY LOOKUPS
    *    Same procedure used in original rolling validation
    *===========================================================================

    use "$output_dir\choice_data_master15.dta", clear
    keep if year==`cutoff'

    * Daily seasonal profile
    preserve
        collapse (mean) avail_lag_day=catch_avail_14d, ///
            by(alt_name mode cal_month cal_day)

        tempfile avail_day
        save `avail_day', replace
    restore

    * Monthly fallback
    preserve
        collapse (mean) avail_lag_month=catch_avail_14d, ///
            by(alt_name mode cal_month)

        tempfile avail_month
        save `avail_month', replace
    restore

    * Annual fallback
    collapse (mean) avail_lag_year=catch_avail_14d, ///
        by(alt_name mode)

    tempfile avail_year
    save `avail_year', replace


    *===========================================================================
    * 2. BUILD FULL-15 FORECAST-YEAR DATA
    *===========================================================================

    use "$output_dir\choice_data_master15.dta", clear
    keep if year==`forecast_year'

    * Confirm complete choice sets
    bysort group: assert _N==15

    bysort group: egen byte nchoice_check=total(choice)
    assert nchoice_check==1
    drop nchoice_check

    * Freeze catch availability at most recent training-year conditions
    drop catch_avail_14d


    *---------------------------------------------------------------------------
    * Daily lookup
    *---------------------------------------------------------------------------

    merge m:1 alt_name mode cal_month cal_day using `avail_day', ///
        keep(master match) nogen

    gen double catch_avail_14d=avail_lag_day
    drop avail_lag_day


    *---------------------------------------------------------------------------
    * Monthly fallback
    *---------------------------------------------------------------------------

    merge m:1 alt_name mode cal_month using `avail_month', ///
        keep(master match) nogen

    replace catch_avail_14d=avail_lag_month if missing(catch_avail_14d)
    drop avail_lag_month


    *---------------------------------------------------------------------------
    * Annual fallback
    *---------------------------------------------------------------------------

    merge m:1 alt_name mode using `avail_year', ///
        keep(master match) nogen

    replace catch_avail_14d=avail_lag_year if missing(catch_avail_14d)
    drop avail_lag_year


    count if missing(catch_avail_14d)

    if r(N)>0 {
        di as error "WARNING: " r(N) ///
            " forecast rows still missing lagged availability in `forecast_year'"
    }


    tempfile forecast_full15
    save `forecast_full15', replace


    *===========================================================================
    * 3. MNL PREDICTIONS
    *===========================================================================

    capture confirm file ///
        "$output_dir\validation_models\mnl_train2010_`cutoff'.ster"

    if _rc==0 {

        use `forecast_full15', clear

        estimates use ///
            "$output_dir\validation_models\mnl_train2010_`cutoff'.ster"

        capture noisily predict double phat, pr

        if _rc==0 {

            * Check predicted probabilities sum to one within choice occasion
            bysort group: egen double psum=total(phat)

            quietly summarize psum, meanonly
            di as result ///
                "MNL `forecast_year' probability sum range: " ///
                %9.6f r(min) " - " %9.6f r(max)

            assert abs(psum-1)<1e-6
            drop psum


            *-------------------------------------------------------------------
            * Convert probabilities to predicted trip totals
            *-------------------------------------------------------------------

            gen double observed_trips = wp_int*choice
            gen double predicted_trips = wp_int*phat


            *-------------------------------------------------------------------
            * Collapse to MONTH x SPECIES
            *-------------------------------------------------------------------

            collapse (sum) observed_trips predicted_trips, ///
                by(cal_month alt_name)


            *-------------------------------------------------------------------
            * Shares within month
            *-------------------------------------------------------------------

            bysort cal_month: egen double total_observed = ///
                total(observed_trips)

            bysort cal_month: egen double total_predicted = ///
                total(predicted_trips)

            gen double observed_share = ///
                observed_trips/total_observed

            gen double predicted_share = ///
                predicted_trips/total_predicted


            *-------------------------------------------------------------------
            * Forecast errors
            *-------------------------------------------------------------------

            gen double trip_error = ///
                predicted_trips-observed_trips

            gen double abs_trip_error = ///
                abs(trip_error)

            gen double pct_trip_error = ///
                100*trip_error/observed_trips if observed_trips>0

            gen double share_error = ///
                predicted_share-observed_share

            gen double abs_share_error = ///
                abs(share_error)

            gen double sq_share_error = ///
                share_error^2


            * Identifiers
            gen int forecast_year=`forecast_year'
            gen int training_end=`cutoff'
            gen str3 model="MNL"


            append using `monthly_results'
            save `monthly_results', replace
        }
        else {
            di as error ///
                "MNL prediction failed for forecast year `forecast_year'"
        }
    }
    else {
        di as error ///
            "MNL model file not found for training cutoff `cutoff'"
    }


    *===========================================================================
    * 4. NESTED-LOGIT PREDICTIONS
    *===========================================================================

    capture confirm file ///
        "$output_dir\validation_models\nl_train2010_`cutoff'.ster"

    if _rc==0 {

        use `forecast_full15', clear

        estimates use ///
            "$output_dir\validation_models\nl_train2010_`cutoff'.ster"

        capture noisily predict double phat, pr hlevel(2)

        if _rc==0 {

            * Check predicted probabilities sum to one within choice occasion
            bysort group: egen double psum=total(phat)

            quietly summarize psum, meanonly
            di as result ///
                "NL `forecast_year' probability sum range: " ///
                %9.6f r(min) " - " %9.6f r(max)

            assert abs(psum-1)<1e-6
            drop psum


            *-------------------------------------------------------------------
            * Convert probabilities to predicted trip totals
            *-------------------------------------------------------------------

            gen double observed_trips = wp_int*choice
            gen double predicted_trips = wp_int*phat


            *-------------------------------------------------------------------
            * Collapse to MONTH x SPECIES
            *-------------------------------------------------------------------

            collapse (sum) observed_trips predicted_trips, ///
                by(cal_month alt_name)


            *-------------------------------------------------------------------
            * Shares within month
            *-------------------------------------------------------------------

            bysort cal_month: egen double total_observed = ///
                total(observed_trips)

            bysort cal_month: egen double total_predicted = ///
                total(predicted_trips)

            gen double observed_share = ///
                observed_trips/total_observed

            gen double predicted_share = ///
                predicted_trips/total_predicted


            *-------------------------------------------------------------------
            * Forecast errors
            *-------------------------------------------------------------------

            gen double trip_error = ///
                predicted_trips-observed_trips

            gen double abs_trip_error = ///
                abs(trip_error)

            gen double pct_trip_error = ///
                100*trip_error/observed_trips if observed_trips>0

            gen double share_error = ///
                predicted_share-observed_share

            gen double abs_share_error = ///
                abs(share_error)

            gen double sq_share_error = ///
                share_error^2


            * Identifiers
            gen int forecast_year=`forecast_year'
            gen int training_end=`cutoff'
            gen str3 model="NL"


            append using `monthly_results'
            save `monthly_results', replace
        }
        else {
            di as error ///
                "NL prediction failed for forecast year `forecast_year'"
        }
    }
    else {
        di as error ///
            "NL model file not found for training cutoff `cutoff'"
    }
}


*===============================================================================
* 5. SAVE FINAL MONTHLY VALIDATION DATA
*===============================================================================

use `monthly_results', clear

sort forecast_year model cal_month alt_name

format observed_trips predicted_trips %15.0fc
format observed_share predicted_share share_error abs_share_error %9.4f
format pct_trip_error %9.1f

compress

save "$output_dir\rolling_validation_monthly.dta", replace


*===============================================================================
* 6. BASIC QC
*===============================================================================
u "$output_dir\rolling_validation_monthly.dta", clear

* Shares should sum to 1 within year x model x month
bysort forecast_year model cal_month: egen double share_obs_check = ///
    total(observed_share)

bysort forecast_year model cal_month: egen double share_pred_check = ///
    total(predicted_share)

assert abs(share_obs_check-1)<1e-6
assert abs(share_pred_check-1)<1e-6

drop share_obs_check share_pred_check


* Display cod results
sort forecast_year cal_month model

list forecast_year cal_month model ///
    observed_trips predicted_trips ///
    observed_share predicted_share share_error ///
    if alt_name=="atlanticcod", ///
    sepby(forecast_year cal_month) noobs


*===============================================================================
* 7. MONTHLY FORECAST-PERFORMANCE SUMMARY
*
* Each observation contributing here is one species x month.
*===============================================================================

preserve

collapse ///
    (mean) mae_month=abs_share_error ///
    (mean) mse_month=sq_share_error ///
    (sum) sum_abs_trip_error=abs_trip_error ///
    (sum) sum_observed_trips=observed_trips, ///
    by(forecast_year model)

gen double rmse_month=sqrt(mse_month)
gen double wape_month=100*sum_abs_trip_error/sum_observed_trips

format mae_month rmse_month %9.4f
format wape_month %9.1f

sort forecast_year model

list forecast_year model mae_month rmse_month wape_month, ///
    sepby(forecast_year) noobs

restore


*===============================================================================
* 8. MONTH LABELS
*===============================================================================

label define month_lbl ///
    1 "Jan" ///
    2 "Feb" ///
    3 "Mar" ///
    4 "Apr" ///
    5 "May" ///
    6 "Jun" ///
    7 "Jul" ///
    8 "Aug" ///
    9 "Sep" ///
    10 "Oct" ///
    11 "Nov" ///
    12 "Dec", replace

label values cal_month month_lbl


*===============================================================================
* 9. ATLANTIC COD: OBSERVED VS FORECAST SHARE BY MONTH
*
* One panel per forecast year.
* Observed series is taken from MNL observations because observed values are
* identical for MNL and NL.
*===============================================================================

twoway ///
    (connected observed_share cal_month ///
        if alt_name=="atlanticcod" & model=="MNL", ///
        msymbol(O) msize(small)) ///
    (connected predicted_share cal_month ///
        if alt_name=="atlanticcod" & model=="MNL", ///
        msymbol(T) msize(small)) ///
    (connected predicted_share cal_month ///
        if alt_name=="atlanticcod" & model=="NL", ///
        msymbol(S) msize(small)), ///
    by(forecast_year, cols(3) note("") compact  legend(order(1 "Observed" 2 "MNL" 3 "Nested logit") ///
        rows(1) position(6))) ///
    xlabel(1(1)12, valuelabel angle(45)) ///
    ytitle("Share of primary-target trips") ///
    xtitle("") ///
    name(cod_monthly_validation, replace)


*===============================================================================
* 10. HADDOCK: OBSERVED VS FORECAST SHARE BY MONTH
*===============================================================================

twoway ///
    (connected observed_share cal_month ///
        if alt_name=="haddock" & model=="MNL", ///
        msymbol(O) msize(small)) ///
    (connected predicted_share cal_month ///
        if alt_name=="haddock" & model=="MNL", ///
        msymbol(T) msize(small)) ///
    (connected predicted_share cal_month ///
        if alt_name=="haddock" & model=="NL", ///
        msymbol(S) msize(small)), ///
    by(forecast_year, cols(3) note("") compact     legend(order(1 "Observed" 2 "MNL" 3 "Nested logit") ///
        rows(1) position(6))) ///
    xlabel(1(1)12, valuelabel angle(45)) ///
    ytitle("Share of primary-target trips") ///
    xtitle("") ///
    name(haddock_monthly_validation, replace)


*===============================================================================
* 11. OPTIONAL: FORECAST ERROR BY MONTH ACROSS ALL SPECIES
*
* This shows whether certain months systematically forecast worse than others.
*===============================================================================

preserve

collapse ///
    (mean) mae_share=abs_share_error ///
    (mean) mse_share=sq_share_error, ///
    by(model cal_month)

gen double rmse_share=sqrt(mse_share)

twoway ///
    (connected mae_share cal_month if model=="MNL", ///
        msymbol(O)) ///
    (connected mae_share cal_month if model=="NL", ///
        msymbol(S)), ///
    xlabel(1(1)12, valuelabel angle(45)) ///
    ytitle("Mean absolute share error") ///
    xtitle("") ///
    legend(order(1 "MNL" 2 "Nested logit") ///
        rows(1) position(6)) ///
    name(monthly_mae_validation, replace)

restore


*===============================================================================
* 12. RETURN TO SAVED MONTHLY DATA
*===============================================================================

use "$output_dir\rolling_validation_monthly.dta", clear
sort forecast_year model cal_month alt_name


*===============================================================================
* PRESENTATION TABLE: MNL VS NESTED LOGIT
* Models estimated using 2010-2024 data
*
* Coefficients with significance stars; no standard errors.
* Adds NL tau parameters and model-fit statistics.
*
* Stars:
*   *   p < 0.10
*   **  p < 0.05
*   *** p < 0.01
*===============================================================================

clear
estimates clear

tempfile table_results

postfile tableout ///
    int order ///
    str60 rowlabel ///
    str4 model ///
    str20 estimate ///
    using `table_results', replace


*-------------------------------------------------------------------------------
* Variables to display
*-------------------------------------------------------------------------------

local model_vars ///
    open_blackseabass ///
    open_haddock ///
    open_scup ///
    open_summerflounder ///
    open_winterflounder ///
    open_atlanticcod_mnth4 ///
    open_atlanticcod_mnth5 ///
    open_atlanticcod_mnth6 ///
    open_atlanticcod_mnth7 ///
    open_atlanticcod_mnth8 ///
    open_atlanticcod_mnth9 ///
    open_atlanticcod_mnth10 ///
    catch_avail_14d ///
    predicted_cost100


*-------------------------------------------------------------------------------
* Readable labels
*-------------------------------------------------------------------------------

local lab_open_blackseabass       "Black sea bass season open"
local lab_open_haddock            "Haddock season open"
local lab_open_scup               "Scup season open"
local lab_open_summerflounder     "Summer flounder season open"
local lab_open_winterflounder     "Winter flounder season open"

local lab_open_atlanticcod_mnth4  "Cod season open x April"
local lab_open_atlanticcod_mnth5  "Cod season open x May"
local lab_open_atlanticcod_mnth6  "Cod season open x June"
local lab_open_atlanticcod_mnth7  "Cod season open x July"
local lab_open_atlanticcod_mnth8  "Cod season open x August"
local lab_open_atlanticcod_mnth9  "Cod season open x September"
local lab_open_atlanticcod_mnth10 "Cod season open x October"

local lab_catch_avail_14d         "Average catch per trip, past two weeks"
local lab_predicted_cost100       "Expected trip cost ($100s)"


*===============================================================================
* 1. MNL
*===============================================================================

estimates use "$output_dir\validation_models\mnl_train2010_2024.ster"
estimates store MNL

local row=0

foreach v of local model_vars {

    local ++row
    local label "`lab_`v''"

    capture scalar b=_b[`v']

    if _rc==0 {

        scalar p=2*normal(-abs(_b[`v']/_se[`v']))

        local stars ""
        if p<0.10 local stars "*"
        if p<0.05 local stars "**"
        if p<0.01 local stars "***"

        local bstring : display %7.3f b
        local bstring="`bstring'`stars'"

        post tableout ///
            (`row') ///
            ("`label'") ///
            ("MNL") ///
            ("`bstring'")
    }
    else {

        post tableout ///
            (`row') ///
            ("`label'") ///
            ("MNL") ///
            ("")
    }
}


*-------------------------------------------------------------------------------
* MNL fit statistics
*-------------------------------------------------------------------------------

scalar ll_mnl=e(ll)
scalar k_mnl=e(rank)

capture scalar n_mnl=e(N_case)

if _rc {
    scalar n_mnl=e(N)
}

scalar aic_mnl=-2*ll_mnl+2*k_mnl
scalar bic_mnl=-2*ll_mnl+ln(n_mnl)*k_mnl


*===============================================================================
* 2. NESTED LOGIT
*===============================================================================

estimates use "$output_dir\validation_models\nl_train2010_2024.ster"
estimates store NL

local row=0

foreach v of local model_vars {

    local ++row
    local label "`lab_`v''"

    capture scalar b=_b[`v']

    if _rc==0 {

        scalar p=2*normal(-abs(_b[`v']/_se[`v']))

        local stars ""
        if p<0.10 local stars "*"
        if p<0.05 local stars "**"
        if p<0.01 local stars "***"

        local bstring : display %7.3f b
        local bstring="`bstring'`stars'"

        post tableout ///
            (`row') ///
            ("`label'") ///
            ("NL") ///
            ("`bstring'")
    }
    else {

        post tableout ///
            (`row') ///
            ("`label'") ///
            ("NL") ///
            ("")
    }
}


*===============================================================================
* 3. AUTOMATICALLY FIND AND ADD NL TAU PARAMETERS
*===============================================================================

local cnames : colfullnames e(b)

local taurow=100
local ntau=0

foreach c of local cnames {

    if strpos(lower("`c'"),"tau") {

        local ++ntau
        local ++taurow

        capture scalar b=_b[`c']

        if _rc==0 {

            scalar p=2*normal(-abs(_b[`c']/_se[`c']))

            local stars ""
            if p<0.10 local stars "*"
            if p<0.05 local stars "**"
            if p<0.01 local stars "***"

            local bstring : display %7.3f b
            local bstring="`bstring'`stars'"

            * Start with Stata's coefficient name
            local taulabel "`c'"

            * Remove common equation-name clutter if present
            local taulabel : subinstr local taulabel "tau:" "", all
            local taulabel : subinstr local taulabel ":tau" "", all

            post tableout ///
                (`taurow') ///
                ("Tau: `taulabel'") ///
                ("NL") ///
                ("`bstring'")

            * Blank MNL cell
            post tableout ///
                (`taurow') ///
                ("Tau: `taulabel'") ///
                ("MNL") ///
                ("")
        }
    }
}


* Check what was found
di as result "Number of tau parameters found: `ntau'"

if `ntau'==0 {
    di as error "No coefficients containing 'tau' were found."
    di as error "Run: estimates restore NL"
    di as error "     matrix colnames e(b)"
    di as error "     matrix colfullnames e(b)"
}


*-------------------------------------------------------------------------------
* NL fit statistics
*-------------------------------------------------------------------------------

scalar ll_nl=e(ll)
scalar k_nl=e(rank)

capture scalar n_nl=e(N_case)

if _rc {
    scalar n_nl=e(N)
}

scalar aic_nl=-2*ll_nl+2*k_nl
scalar bic_nl=-2*ll_nl+ln(n_nl)*k_nl


*===============================================================================
* 4. MODEL FIT STATISTICS
*===============================================================================

* Log likelihood
local fitrow=201

local x : display %12.1f ll_mnl
post tableout (`fitrow') ("Log likelihood") ("MNL") ("`x'")

local x : display %12.1f ll_nl
post tableout (`fitrow') ("Log likelihood") ("NL") ("`x'")


* AIC
local ++fitrow

local x : display %12.1f aic_mnl
post tableout (`fitrow') ("AIC") ("MNL") ("`x'")

local x : display %12.1f aic_nl
post tableout (`fitrow') ("AIC") ("NL") ("`x'")


* BIC
local ++fitrow

local x : display %12.1f bic_mnl
post tableout (`fitrow') ("BIC") ("MNL") ("`x'")

local x : display %12.1f bic_nl
post tableout (`fitrow') ("BIC") ("NL") ("`x'")


* Choice occasions
local ++fitrow

local x : display %12.0fc n_mnl
post tableout (`fitrow') ("Choice occasions") ("MNL") ("`x'")

local x : display %12.0fc n_nl
post tableout (`fitrow') ("Choice occasions") ("NL") ("`x'")


* Number of estimated parameters
local ++fitrow

local x : display %8.0f k_mnl
post tableout (`fitrow') ("Parameters") ("MNL") ("`x'")

local x : display %8.0f k_nl
post tableout (`fitrow') ("Parameters") ("NL") ("`x'")


postclose tableout


*===============================================================================
* 5. RESHAPE INTO PRESENTATION TABLE
*===============================================================================

use `table_results', clear

sort order model

reshape wide estimate, i(order rowlabel) j(model) string

rename estimateMNL MNL
rename estimateNL  NL

sort order

order rowlabel MNL NL

label variable rowlabel "Variable"
label variable MNL "Multinomial logit"
label variable NL  "Nested logit"


*-------------------------------------------------------------------------------
* Review table in Stata
*-------------------------------------------------------------------------------

list rowlabel MNL NL, noobs clean


*===============================================================================
* 6. EXPORT PRESENTATION TABLE TO WORD
*===============================================================================

putdocx clear
putdocx begin, pagesize(letter) font("Calibri", 10)

* Title
putdocx paragraph, halign(center)
putdocx text ("Fishery Choice Model Estimation Results"), bold font("Calibri", 12)

putdocx paragraph, halign(center)
putdocx text ("Estimation sample: 2010-2024"), italic font("Calibri", 10)


*-------------------------------------------------------------------------------
* Create table from current dataset
*-------------------------------------------------------------------------------

putdocx table results = data(rowlabel MNL NL), ///
    varnames ///
    border(start, nil) ///
    border(end, nil) ///
    border(insideV, nil) ///
    border(insideH, nil)


*-------------------------------------------------------------------------------
* Column headings
*-------------------------------------------------------------------------------

putdocx table results(1,1) = ("Variable"), bold
putdocx table results(1,2) = ("Multinomial logit"), bold
putdocx table results(1,3) = ("Nested logit"), bold

putdocx table results(1,.), ///
    border(top, single) ///
    border(bottom, single)


*-------------------------------------------------------------------------------
* Alignment
*-------------------------------------------------------------------------------

putdocx table results(.,1), halign(left)
putdocx table results(.,2), halign(center)
putdocx table results(.,3), halign(center)


*-------------------------------------------------------------------------------
* Bottom border
*-------------------------------------------------------------------------------

local lastrow = _N + 1

putdocx table results(`lastrow',.), ///
    border(bottom, single)


*-------------------------------------------------------------------------------
* Notes
*-------------------------------------------------------------------------------

putdocx paragraph

putdocx paragraph
putdocx text ("Notes: "), bold
putdocx text ("Entries are coefficient estimates. ")
putdocx text ("* p < 0.10, ** p < 0.05, *** p < 0.01. ")
putdocx text ("Models are estimated using survey weights with standard errors clustered by PSU. ")
putdocx text ("Trip cost is measured in hundreds of dollars.")


*-------------------------------------------------------------------------------
* Export
*-------------------------------------------------------------------------------

putdocx save ///
    "$output_dir\fishery_choice_model_results_2010_2024.docx", ///
    replace