* Rolling fishery-choice forecasts: cutoff-year inputs + forecast-year open status
* Conditional logit and nested logit; forecast-year outcomes are used only for validation.
* Stata 19. Edit paths and forecast-year range below.
version 19
clear all
set more off
set seed 03211990

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
local first_forecast=2016
local last_forecast=2025
local first_training=2010

* Experience is disabled by default, matching the simplified NL specification.
* Set use_ffdays=1 to add experience to BOTH models and apply complete-case screening.
* Optional percentile exclusion is calculated on training cases only.
* Set to 0 to retain all logically valid ffdays12 values.
local use_ffdays=0
local trim_ffdays=1

* Retain your existing missing-catch-to-zero convention. Set to 0 to require
* nonmissing catch estimates instead, including unmatched availability keys.
local missing_catch_zero=1

capture program drop screen_species_month_open
program define screen_species_month_open, rclass
    version 17
    syntax, SPECIES(varname) MONTH(varname numeric) OPEN(varname numeric) ///
        [ONLYSPECIES(string) MINREGS(integer 2) MINCASES(integer 50) MINCHOICES(integer 3) ///
         MINYEARS(integer 0) MINPSUS(integer 0) MINSTRATA(integer 0) MINOVERLAPCASES(integer 10)]

    confirm string variable `species'
    assert inlist(`open', 0, 1)
    assert !missing(`species', `month', state, mode, date, year, strat_id, psu_id, choice)
    assert inlist(choice, 0, 1)

    local open_vars
    local open_species_list
    local open_month_list

    tempvar reg_tag year_tag psu_tag n_open_sm n_closed_sm overlap_tag

    * Observed regulatory records; these are not independent policy episodes.
    quietly egen byte `reg_tag'=tag(`species' `month' state mode date `open')

    * Years represented under each status.
    quietly egen byte `year_tag'=tag(`species' `month' `open' year)

    * PSU identity includes year and survey stratum to handle reused identifiers.
    quietly egen byte `psu_tag'=tag(`species' `month' `open' year strat_id psu_id)

    * Open/closed support within the same species-month-state-mode combination.
    quietly bysort `species' `month' state mode: egen long `n_open_sm'=total(`open'==1)
    quietly bysort `species' `month' state mode: egen long `n_closed_sm'=total(`open'==0)
    quietly egen byte `overlap_tag'=tag(`species' `month' state mode)

    quietly levelsof `species', local(species_values)

    foreach s of local species_values {
        if "`onlyspecies'"!="" {
            local wanted : list s in onlyspecies
            if !`wanted' continue
        }
        quietly levelsof `month' if `species'=="`s'", local(month_values)

        foreach m of local month_values {

            * Count support separately for closed (0) and open (1) conditions.
            forvalues z=0/1 {
                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z'
                local cases`z'=r(N)

                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z' & choice==1
                local choices`z'=r(N)

                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z' & `reg_tag'==1
                local regs`z'=r(N)

                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z' & `year_tag'==1
                local years`z'=r(N)

                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z' & `psu_tag'==1
                local psus`z'=r(N)
            }

            * Count state-mode combinations with adequate cases under both statuses.
            quietly count if `species'=="`s'" & `month'==`m' & `overlap_tag'==1 ///
                & `n_open_sm'>=`minoverlapcases' & `n_closed_sm'>=`minoverlapcases'
            local overlap_strata=r(N)

            * Record every failed criterion.
            local reasons
            if `regs1'<`minregs' | `regs0'<`minregs' local reasons "`reasons' records;"
            if `cases1'<`mincases' | `cases0'<`mincases' local reasons "`reasons' cases;"
            if `choices1'<`minchoices' | `choices0'<`minchoices' local reasons "`reasons' choices;"
            if `years1'<`minyears' | `years0'<`minyears' local reasons "`reasons' years;"
            if `psus1'<`minpsus' | `psus0'<`minpsus' local reasons "`reasons' PSUs;"
            if `overlap_strata'<`minstrata' local reasons "`reasons' state-mode overlap;"

            if "`reasons'"=="" {
                local newvar open_`s'_mnth`m'
                capture drop `newvar'
                quietly gen byte `newvar'=(`species'=="`s'" & `month'==`m' & `open'==1)
                label variable `newvar' "`s': retention open in month `m'"

                local open_vars `open_vars' `newvar'
                local open_species_list `open_species_list' `s'
                local open_month_list `open_month_list' `m'

                di as result "INCLUDED: `newvar'"
            }
            else {
                di as text "Excluded: `s', month `m'; failed:`reasons'"
            }

            di as text "  Open/closed: records=`regs1'/`regs0'; cases=`cases1'/`cases0'; choices=`choices1'/`choices0'"
            di as text "  Open/closed: years=`years1'/`years0'; PSUs=`psus1'/`psus0'; supported state-mode combinations=`overlap_strata'"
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
* OPENING EFFECTS: DIRECT SPECIES SLOPES + POOL + COD/HADDOCK MONTH DEVIATIONS
*===============================================================================
capture program drop screen_open_hierarchy
program define screen_open_hierarchy, rclass
    version 19
    syntax, [MINREGS(integer 2) MINCASES(integer 50) MINCHOICES(integer 3) ///
        MINYEARS(integer 0) MINPSUS(integer 0) MINSTRATA(integer 0) MINOVERLAPCASES(integer 10)]

    * Annual support uses the same criteria as monthly support, pooled over months.
    * One well-supported species stays in the pool to provide opening variation.
    * Prefer a pool anchor other than cod/haddock so their direct slopes remain explicit.
    tempvar annual_cell
    quietly gen byte `annual_cell'=1
    screen_species_month_open, species(alt_name) month(`annual_cell') open(open) ///
        minregs(`minregs') mincases(`mincases') minchoices(`minchoices') ///
        minyears(`minyears') minpsus(`minpsus') minstrata(`minstrata') minoverlapcases(`minoverlapcases')
    local annual_candidates `r(varlist)'
    local annual_species `r(specieslist)'
    local n : word count `annual_species'
    if `n'==0 {
        di as error "No species passes annual opening support; pooled opening effect is not adequately supported under these criteria."
        exit 498
    }

    local reference
    local best=-1
    * First pass excludes cod/haddock; second pass is used only if necessary.
    forvalues pass=1/2 {
        if "`reference'"!="" continue
        foreach sp of local annual_species {
            if `pass'==1 & inlist("`sp'", "atlanticcod", "haddock") continue
            quietly count if alt_name=="`sp'" & open==0 & choice==1
            local n0=r(N)
            quietly count if alt_name=="`sp'" & open==1 & choice==1
            local support=min(`n0', r(N))
            if `support'>`best' {
                local best=`support'
                local reference `sp'
            }
        }
    }
    di as result "Supported species retained in opening pool: `reference'"
    di as text "Species failing annual screening share the pooled opening slope with the supported anchor."

    local species_vars
    local species_names
    forvalues q=1/`n' {
        local old : word `q' of `annual_candidates'
        local sp : word `q' of `annual_species'
        if "`sp'"=="`reference'" {
            drop `old'
        }
        else {
            local v osp_`sp'
            capture drop `v'
            rename `old' `v'
            label variable `v' "Direct opening effect: `sp'"
            local species_vars `species_vars' `v'
            local species_names `species_names' `sp'
        }
    }

    * The direct species variables and pool partition all alternatives.
    * No common open regressor is included in this parameterization.
    capture drop open_pool
    quietly gen byte open_pool=open
    foreach sp of local species_names {
        quietly replace open_pool=0 if alt_name=="`sp'"
    }
    label variable open_pool "Opening effect for pooled species, including supported anchor"
    quietly levelsof alt_name, local(all_species) clean
    local pooled_species : list all_species - species_names
    di as result "Pooled opening species: `pooled_species'"

    * Generate candidate monthly deviations ONLY for cod and haddock.
    screen_species_month_open, species(alt_name) month(cal_month) open(open) ///
        onlyspecies("atlanticcod haddock") minregs(`minregs') mincases(`mincases') minchoices(`minchoices') ///
        minyears(`minyears') minpsus(`minpsus') minstrata(`minstrata') minoverlapcases(`minoverlapcases')
    local candidate_vars `r(varlist)'
    local candidate_species `r(specieslist)'
    local candidate_months `r(monthlist)'
    local monthly_vars
    local monthly_species
    local monthly_months
    local reference_species
    local reference_months
    local nc : word count `candidate_vars'

    foreach sp in atlanticcod haddock {
        local base_month
        local best=-1
        if `nc'>0 {
            forvalues q=1/`nc' {
                local ss : word `q' of `candidate_species'
                local mm : word `q' of `candidate_months'
                if "`ss'"!="`sp'" continue
                quietly count if alt_name=="`sp'" & cal_month==`mm' & open==0 & choice==1
                local n0=r(N)
                quietly count if alt_name=="`sp'" & cal_month==`mm' & open==1 & choice==1
                local support=min(`n0', r(N))
                if `support'>`best' {
                    local best=`support'
                    local base_month=`mm'
                }
            }
        }
        if "`base_month'"!="" {
            local reference_species `reference_species' `sp'
            local reference_months `reference_months' `base_month'
            di as result "`sp': reference opening month `base_month'; excluded monthly cells also share its base slope"
        }
        else {
            di as text "`sp': no supported monthly opening deviations"
        }
        if `nc'>0 {
            forvalues q=1/`nc' {
                local ss : word `q' of `candidate_species'
                local mm : word `q' of `candidate_months'
                local old : word `q' of `candidate_vars'
                if "`ss'"!="`sp'" continue
                if "`mm'"=="`base_month'" {
                    drop `old'
                }
                else {
                    local v omdev_`sp'_m`mm'
                    capture drop `v'
                    rename `old' `v'
                    label variable `v' "`sp': opening deviation in month `mm' from species base slope"
                    local monthly_vars `monthly_vars' `v'
                    local monthly_species `monthly_species' `sp'
                    local monthly_months `monthly_months' `mm'
                }
            }
        }
    }
    return local pooledspecies "`pooled_species'"
    return local speciesvars "`species_vars'"
    return local speciesnames "`species_names'"
    return local monthvars "`monthly_vars'"
    return local monthspecies "`monthly_species'"
    return local monthnumbers "`monthly_months'"
    return local reference "`reference'"
    return local refmonthspecies "`reference_species'"
    return local refmonths "`reference_months'"
end

*===============================================================================
* A. PREPARE REGULATIONS AND HISTORICAL CHOICE DATA
*===============================================================================

use "$input_dir\daily_rec_regulations_2010_2025.dta", clear
rename prim1_common alt_name
keep state mode date alt_name open
keep if inlist(mode, "fh", "pr")
isid state mode date alt_name
bysort state mode date: assert _N==15
assert inlist(open, 0, 1)
tempfile regs
save `regs', replace

use "$input_dir\trip_data.dta", clear
rename mode1 mode
gen byte in_sample=(inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
    inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
    inlist(prim1_common, "summerflounder", "tautog", "tuna", "winterflounder")) & inlist(mode, "pr", "fh") & area_s=="WGOM"
keep if in_sample & inrange(year, `first_training', `last_forecast'-1)
assert year==year(date)
assert !missing(psu_id, strat_id, id_code, state, mode, date, year)

* Require regulation coverage for every historical trip before expanding.
preserve
use `regs', clear
keep state mode date
duplicates drop
isid state mode date
tempfile regulation_dates
save `regulation_dates', replace
restore
merge m:1 state mode date using `regulation_dates', keep(master match) generate(reg_match)
assert reg_match==3
drop reg_match

* Use regulatory open, not a possibly pre-existing trip-file variable.
capture drop open
joinby state mode date using `regs'
merge m:1 alt_name using "$output_dir\trip_cost_species_codes.dta", keep(master match) generate(cost_code_match)
assert cost_code_match==3
drop cost_code_match

egen long group=group(psu_id strat_id id_code state mode date year)
encode alt_name, gen(alt)
gen byte choice=(prim1_common==alt_name)
bysort group: assert _N==15
bysort group: egen byte n_choice=total(choice)
assert n_choice==1
drop n_choice
isid group alt

* Match trip-cost and catch-availability numeric mode coding: fh=1, pr=2.
destring wave, replace
destring area_x, replace
gen byte mode_cost=cond(mode=="fh", 1, 2)
drop mode
rename mode_cost mode
assert !missing(primary_target, mode, area_x, wave)

capture drop state_id mode_id
capture confirm numeric variable state
if _rc {
    encode state, gen(state_id)
}
else {
    clonevar state_id=state
}
clonevar mode_id=mode
assert !missing(state_id, mode_id)

* Distinguish PSUs reused across years or strata.
egen long survey_psu=group(year strat_id psu_id)

* This external cost model is held fixed across rolling windows. Its inputs and
* estimation data must themselves be available at the historical forecast origin.
estimates use "$output_dir\trip_cost_model.ster"
predict double predicted_cost, mu
gen double predicted_cost100=predicted_cost/100

merge m:1 state date alt_name mode using "$output_dir\availability_state.dta", ///
    keep(master match) keepusing(catch_avail_14d) generate(avail_match)
tabulate alt_name avail_match, missing
drop avail_match
if `missing_catch_zero' {
    replace catch_avail_14d=0 if missing(catch_avail_14d)
}
assert !missing(catch_avail_14d, predicted_cost100)

gen byte cal_month=month(date)
gen byte cal_day=day(date)

bysort group: assert wp_int==wp_int[1]

* Logical experience cleaning only; percentile exclusion is training-specific.
replace ffdays2=round(ffdays2)
replace ffdays12=round(ffdays12)
replace ffdays12=. if !missing(ffdays12) & !inrange(ffdays12, 0, 365)
replace ffdays12=. if !missing(ffdays2, ffdays12) & ffdays2>ffdays12
replace ffdays12=. if !missing(ffdays2) & ffdays2>=62
bysort group: assert ffdays12==ffdays12[1]

* Preserve the seven-nest membership in the supplied code.
nlogitgen species_group17=alt( ///
    ground: atlanticcod | haddock | pollock | acadianredfish, ///
    benthic: summerflounder | winterflounder | tautog, ///
    seabass: blackseabass | scup, ///
    pelagic: stripedbass | bluefish | littletunny, ///
    shark: blueshark, mako: shortfinmako, tuna: tuna)
assert !missing(species_group17)

* Singleton nests have no separately identified dissimilarity parameter.
constraint define 901 [shark_tau]_cons=1
constraint define 902 [mako_tau]_cons=1
constraint define 903 [tuna_tau]_cons=1

compress
save "$output_dir\choice_data_master15.dta", replace

* Initialize a typed empty forecast-results dataset, even if all models fail.
clear
set obs 1
gen int forecast_year=.
gen int training_end=.
gen str3 model=""
gen str32 alt_name=""
gen double predicted_trips=.
gen double predicted_share=.
gen double total_predicted=.
gen long forecast_cases=.
drop in 1
tempfile species_results
save `species_results', replace

tempname postfit
postfile `postfit' int(forecast_year training_end) str3 model int return_code ///
    byte converged double(ll k ncases aic bic) using "$output_dir\rolling_model_fit.dta", replace

*===============================================================================
* B. ROLLING TRAINING AND FORECASTS
*===============================================================================

forvalues forecast_year=`first_forecast'/`last_forecast' {
    local cutoff=`forecast_year'-1
    di as text "Training through `cutoff'; forecasting `forecast_year'"
    use "$output_dir\choice_data_master15.dta", clear
    keep if inrange(year, `first_training', `cutoff')

    * Screen and estimate on the same eligible cases.
    egen byte case_tag=tag(group)
    quietly count if case_tag
    local raw_cases=r(N)
    local ff_threshold=365
    if `use_ffdays' & `trim_ffdays' {
        quietly count if case_tag & !missing(ffdays12)
        if r(N)==0 {
            di as error "No valid fishing-experience cases for training through `cutoff'"
            exit 2000
        }
        quietly _pctile ffdays12 if case_tag & !missing(ffdays12), p(99.95)
        local ff_threshold=r(r1)
    }
    if `use_ffdays' {
        drop if missing(ffdays12) | ffdays12>`ff_threshold'
    }
    quietly count if case_tag
    local eligible_cases=r(N)
    di as text "Eligible training cases: `eligible_cases' of `raw_cases'; ffdays12 threshold: `ff_threshold'"
    drop case_tag
    assert _N>0
    bysort group: assert _N==15

    screen_open_hierarchy, minregs(2) mincases(50) minchoices(3) ///
        minyears(0) minpsus(0) minstrata(0) minoverlapcases(10)
    local open_species_vars `r(speciesvars)'
    local open_species_names `r(speciesnames)'
    local open_species_month_vars `r(monthvars)'
    local opening_species `r(monthspecies)'
    local opening_months `r(monthnumbers)'
    local open_reference `r(reference)'
    local open_pooled_species `r(pooledspecies)'
    local open_refmonth_species `r(refmonthspecies)'
    local open_refmonths `r(refmonths)'

    * Persist the exact specification and reference choices for each window.
    file open opening_spec using "$output_dir\opening_specification_`forecast_year'.txt", write replace
    file write opening_spec "Supported pool anchor: `open_reference'" _n
    file write opening_spec "Direct species opening variables: `open_species_vars'" _n
    file write opening_spec "Pooled opening species: `open_pooled_species'" _n
    file write opening_spec "Cod/haddock monthly deviations: `open_species_month_vars'" _n
    file write opening_spec "Reference-month species: `open_refmonth_species'" _n
    file write opening_spec "Reference months (same order): `open_refmonths'" _n
    file close opening_spec

    screen_alt_interactions, cell(state_id) prefix(ast) celltag(state) mincases(100) minchoices(10)
    local altstate_vars `r(varlist)'
    local altstate_species `r(specieslist)'
    local altstate_cells `r(celllist)'

    screen_alt_interactions, cell(mode_id) prefix(ad) celltag(mode) mincases(100) minchoices(10)
    local altmode_vars `r(varlist)'
    local altmode_species `r(specieslist)'
    local altmode_cells `r(celllist)'

    screen_alt_interactions, cell(cal_month) prefix(am) celltag(mnth) mincases(50) minchoices(5)
    local altmonth_vars `r(varlist)'
    local altmonth_species `r(specieslist)'
    local altmonth_cells `r(celllist)'

    * Common catch/cost slopes; direct species opening slopes plus a pooled group.
    * Alternative constants and experience slopes are supplied by the estimators.
    local experience
    local experience_option
    if `use_ffdays' {
        local experience ffdays12
        local experience_option casevars(ffdays12)
    }
    local model_vars open_pool `open_species_vars' `open_species_month_vars' `altstate_vars' `altmode_vars' `altmonth_vars' catch_avail_14d predicted_cost100
    tempfile training_data
    save `training_data', replace

    * Fit both models on the same prepared training data.
    local mnl_ok=0
    local nl_ok=0
				
    foreach model in MNL {
        use `training_data', clear
        if "`model'"=="MNL" {
            capture noisily asclogit choice `model_vars' [pweight=wp_int], ///
                `experience_option' case(group) alternatives(alt) vce(cluster survey_psu)
        }
        else {
            capture noisily nlogit choice `model_vars' [pweight=wp_int] ///
                || species_group17: || alt:, case(group) vce(cluster survey_psu) ///
                difficult technique(bfgs 10 nr 5) iterate(100)
        }
        local fit_rc=_rc
        local conv=0
        local ll=.
        local k=.
        local ncases=.
        local aic=.
        local bic=.
        if `fit_rc'==0 {
            local conv=e(converged)
            local ll=e(ll)
            local k=e(rank)
            egen byte fit_case=tag(group) if e(sample)
            quietly count if fit_case==1
            local ncases=r(N)
            drop fit_case
            local aic=-2*`ll'+2*`k'
            local bic=-2*`ll'+ln(`ncases')*`k'
            if `conv'==1 {
                if "`model'"=="MNL" {
                    estimates save "$output_dir\mnl_train2010_`cutoff'.ster", replace
                    local mnl_ok=1
                }
                else {
                    estimates save "$output_dir\nl_train2010_`cutoff'.ster", replace
                    local nl_ok=1
                }
            }
        }
        post `postfit' (`forecast_year') (`cutoff') ("`model'") (`fit_rc') ///
            (`conv') (`ll') (`k') (`ncases') (`aic') (`bic')
        if `fit_rc'!=0 | `conv'!=1 {
            di as error "`model' failed or did not converge: forecast `forecast_year'; return code `fit_rc'"
        }
    }

    if !`mnl_ok' & !`nl_ok' continue

    * Forecast-year regulatory file is the ONLY forecast-year input.
    * Replace this source with a proposed-regulation file for prospective use.
    use `regs', clear
    keep if year(date)==`forecast_year'
    gen byte forecast_mode=1 if mode=="fh"
    replace forecast_mode=2 if mode=="pr"
    assert !missing(forecast_mode)
    drop mode
    rename forecast_mode mode
    rename open open_forecast
    isid state mode date alt_name
    tempfile forecast_open
    save `forecast_open', replace

    * Reuse eligible cutoff-year cases, including their original weights,
    * costs, catch, experience, state, mode, and training-selected controls.
    use `training_data', clear
    keep if year==`cutoff'
    assert _N>0
    rename date cutoff_date
    rename open open_cutoff
    gen double date=mdy(month(cutoff_date), day(cutoff_date), `forecast_year')
    format cutoff_date date %td
    quietly count if missing(date)
    di as text "Rows omitted because calendar date cannot map to forecast year: " r(N)
    drop if missing(date)
    replace year=`forecast_year'
    * Month and day are unchanged for retained cases.
    assert cal_month==month(date) & cal_day==day(date)

    merge m:1 state mode date alt_name using `forecast_open', keep(master match) generate(open_match)
    assert open_match==3
    assert inlist(open_forecast, 0, 1)
    drop open_match
    rename open_forecast open

    * Recreate the opening interactions using forecast-year open status.
    * Other interactions remain exactly as saved in training_data.
    replace open_pool=open
    foreach sp of local open_species_names {
        replace open_pool=0 if alt_name=="`sp'"
    }
    local n_species_open : word count `open_species_vars'
    if `n_species_open'>0 {
        forvalues q=1/`n_species_open' {
            local v : word `q' of `open_species_vars'
            local sp : word `q' of `open_species_names'
            replace `v'=(alt_name=="`sp'" & open==1)
        }
    }
    egen double opening_partition=rowtotal(open_pool `open_species_vars')
    assert opening_partition==open
    drop opening_partition
    local n_open : word count `open_species_month_vars'
    if `n_open'>0 {
        forvalues q=1/`n_open' {
            local v : word `q' of `open_species_month_vars'
            local s : word `q' of `opening_species'
            local m : word `q' of `opening_months'
            replace `v'=(alt_name=="`s'" & cal_month==`m' & open==1)
        }
    }
    foreach v of local model_vars {
        confirm numeric variable `v'
        assert !missing(`v')
    }
    bysort group: assert _N==15
    isid group alt
    egen byte forecast_case_tag=tag(group)
    quietly count if forecast_case_tag
    local forecast_cases=r(N)
    quietly summarize wp_int if forecast_case_tag, meanonly
    local forecast_weight=r(sum)
    drop forecast_case_tag
    di as text "Forecast cases: `forecast_cases'; retained cutoff-year weighted total: `forecast_weight'"
    * choice remains a historical label only; it is never scored or aggregated.
    tempfile forecast_full15
    save `forecast_full15', replace

    foreach model in MNL {
        if "`model'"=="MNL" {
            local model_ok=`mnl_ok'
            local model_file "$output_dir\mnl_train2010_`cutoff'.ster"
        }
        else {
            local model_ok=`nl_ok'
            local model_file "$output_dir\nl_train2010_`cutoff'.ster"
        }
        if `model_ok' {
            use `forecast_full15', clear
            estimates use "`model_file'"
            if "`model'"=="MNL" {
                capture noisily predict double phat, pr
            }
            else {
                capture noisily predict double phat, pr hlevel(2)
            }
            local prediction_rc=_rc
            if `prediction_rc'!=0 {
                di as error "`model' prediction failed for `forecast_year'; return code `prediction_rc'"
                continue
            }
            assert !missing(phat)
            assert inrange(phat, 0, 1)
            bysort group: egen double psum=total(phat)
            assert abs(psum-1)<1e-6
            drop psum

            gen double predicted_trips=wp_int*phat
            collapse (sum) predicted_trips, by(alt_name)
            egen double total_predicted=total(predicted_trips)
            assert total_predicted>0
            assert abs(total_predicted-`forecast_weight')<1e-6*max(1, `forecast_weight')
            gen double predicted_share=predicted_trips/total_predicted
            gen int forecast_year=`forecast_year'
            gen int training_end=`cutoff'
            gen str3 model="`model'"
            gen long forecast_cases=`forecast_cases'
            append using `species_results'
            save `species_results', replace
        }
    }
}

postclose `postfit'

*===============================================================================
* C. SAVE AND DISPLAY FORECASTS AND TRAINING FIT STATISTICS
*===============================================================================

use `species_results', clear
sort forecast_year model alt_name
format predicted_trips total_predicted %15.0fc
format predicted_share %9.4f
save "$output_dir\rolling_forecast_species.dta", replace
export delimited using "$output_dir\rolling_forecast_species.csv", replace
list forecast_year model alt_name predicted_trips predicted_share forecast_cases, sepby(forecast_year model) noobs

use "$output_dir\rolling_model_fit.dta", clear
sort forecast_year model
format ll aic bic %15.1fc
save "$output_dir\rolling_model_fit.dta", replace
list, sepby(forecast_year) noobs

*===============================================================================
* D. RETROSPECTIVE VALIDATION: ACTUAL FORECAST-YEAR OUTCOMES
*===============================================================================
* This section runs AFTER all predictions have been created and saved.
* Forecast-year outcomes do not enter training, screening, covariates, weights,
* or prediction. Read observed trips directly, without expanding choice sets.
* Use all valid-weight target-species trips in the same state/mode/area domain;
* do not exclude observed trips because experience or model covariates are missing.

use "$input_dir\trip_data.dta", clear
rename mode1 mode
gen byte in_sample=(inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
    inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
    inlist(prim1_common, "summerflounder", "tautog", "tuna", "winterflounder")) & inlist(mode, "pr", "fh") & area_s=="WGOM"
keep if in_sample & inrange(year, `first_forecast', `last_forecast')

rename year forecast_year
rename prim1_common alt_name
gen double observed_trips=wp_int
collapse (sum) observed_trips, by(forecast_year alt_name)
tempfile actual_species
save `actual_species', replace

* A species with no sampled target trips in an otherwise observed year has a
* zero survey point estimate. Build a complete 15-species grid for each year.
use `regs', clear
gen int forecast_year=year(date)
keep if inrange(forecast_year, `first_forecast', `last_forecast')
keep forecast_year alt_name
duplicates drop
isid forecast_year alt_name
bysort forecast_year: assert _N==15
merge 1:1 forecast_year alt_name using `actual_species', assert(master match) nogen
bysort forecast_year: egen double total_observed=total(observed_trips)
assert total_observed>0
replace observed_trips=0 if missing(observed_trips)
gen double observed_share=observed_trips/total_observed
save `actual_species', replace

use "$output_dir\rolling_forecast_species.dta", clear
merge m:1 forecast_year alt_name using `actual_species', keep(master match) generate(outcome_match)
assert outcome_match==3
drop outcome_match

* Errors are predicted minus observed. Shares are fractions; pp means
* percentage points. Trip forecasts retain the cutoff-year weighted total.
gen double trip_error=predicted_trips-observed_trips
gen double abs_trip_error=abs(trip_error)
gen double sq_trip_error=trip_error^2
gen double pct_trip_error=100*trip_error/observed_trips if observed_trips>0
gen double share_error=predicted_share-observed_share
gen double abs_share_error=abs(share_error)
gen double sq_share_error=share_error^2
gen double share_error_pp=100*share_error
gen double total_trip_error=total_predicted-total_observed

sort forecast_year model alt_name
format predicted_trips observed_trips trip_error total_predicted total_observed %15.0fc
format predicted_share observed_share share_error %9.4f
format pct_trip_error share_error_pp %9.2f
save "$output_dir\rolling_validation_species.dta", replace
export delimited using "$output_dir\rolling_validation_species.csv", replace
list forecast_year model alt_name predicted_trips observed_trips predicted_share observed_share share_error_pp, ///
    sepby(forecast_year model) noobs

* Annual errors across the 15 species (not monthly errors).
* MAE/RMSE are unweighted across species; WAPE uses summed absolute trip errors.
* TVD is half the sum of absolute share errors, in fraction units.
collapse (mean) mae_trip=abs_trip_error mse_trip=sq_trip_error mae_share=abs_share_error mse_share=sq_share_error ///
    (sum) sum_abs_trip_error=abs_trip_error sum_abs_share_error=abs_share_error ///
    (firstnm) total_predicted total_observed forecast_cases, by(forecast_year training_end model)
gen double rmse_trip=sqrt(mse_trip)
gen double rmse_share=sqrt(mse_share)
gen double mae_share_pp=100*mae_share
gen double rmse_share_pp=100*rmse_share
gen double tvd=.5*sum_abs_share_error
gen double wape_trip=100*sum_abs_trip_error/total_observed
gen double total_trip_error=total_predicted-total_observed
gen double pct_total_trip_error=100*total_trip_error/total_observed
drop mse_trip mse_share sum_abs_trip_error sum_abs_share_error
sort forecast_year model
format mae_trip rmse_trip total_predicted total_observed total_trip_error %15.0fc
format mae_share rmse_share tvd %9.4f
format mae_share_pp rmse_share_pp wape_trip pct_total_trip_error %9.2f
save "$output_dir\rolling_validation_overall.dta", replace
export delimited using "$output_dir\rolling_validation_overall.csv", replace
list forecast_year model mae_trip rmse_trip mae_share_pp rmse_share_pp tvd wape_trip, sepby(forecast_year) noobs

* No individual-choice scores: forecast cases are cutoff-year anglers, not
* matched forecast-year respondents. AIC/BIC are training diagnostics only.
* Trip errors reflect allocation errors AND differences in annual total activity.
* Predicted trips use retained cutoff-year weights (complete cases if experience is enabled) without
* automatic reweighting; observed totals use the full target-domain sample.
