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

* Monthly comparison plots: one panel per forecast year; shares are within month.
local plot_first_year=2020
local plot_species "atlanticcod haddock stripedbass blackseabass summerflounder cod_haddock"

* Optional interval file from the earlier MRIP bootstrap routine.
local interval_file "$output_dir\mrip_observed_share_uncertainty.dta"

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

use "$output_dir\daily_rec_regulations_2010_2025.dta", clear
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
replace catch_avail_14d=0 if missing(catch_avail_14d)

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
gen byte cal_month=.
tempfile monthly_results
save `monthly_results', replace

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
            preserve
            collapse (sum) predicted_trips, by(cal_month alt_name)
            bysort cal_month: egen double total_predicted=total(predicted_trips)
            assert total_predicted>0
            gen double predicted_share=predicted_trips/total_predicted
            gen int forecast_year=`forecast_year'
            gen int training_end=`cutoff'
            gen str3 model="`model'"
            gen long forecast_cases=`forecast_cases'
            append using `monthly_results'
            save `monthly_results', replace
            restore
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

use `monthly_results', clear
isid forecast_year model cal_month alt_name
sort forecast_year model cal_month alt_name
save "$output_dir\rolling_forecast_monthly.dta", replace
export delimited using "$output_dir\rolling_forecast_monthly.csv", replace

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
local first_forecast=2016
local last_forecast=2025
local first_training=2010

* Monthly comparison plots: one panel per forecast year; shares are within month.
local plot_first_year=2020
local plot_species "atlanticcod haddock stripedbass blackseabass summerflounder cod_haddock"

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


*===============================================================================
* E. MONTHLY OBSERVED OUTCOMES AND VALIDATION
*===============================================================================
* Outcomes enter here only, after every forecast has been generated.
use "$input_dir\trip_data.dta", clear
rename mode1 mode
gen byte in_sample=(inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
    inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
    inlist(prim1_common, "summerflounder", "tautog", "tuna", "winterflounder")) & inlist(mode, "pr", "fh") & area_s=="WGOM"
keep if in_sample & inrange(year, `first_forecast', `last_forecast')

gen byte cal_month=month(date)
assert inrange(cal_month, 1, 12)
rename year forecast_year
rename prim1_common alt_name
gen double observed_trips=wp_int
collapse (sum) observed_trips, by(forecast_year cal_month alt_name)
tempfile observed_monthly
save `observed_monthly', replace

* Complete regulatory year-month-species grid; an entirely absent month is
* flagged, not treated as an observed zero-total month with valid shares.
use `regs', clear
gen int forecast_year=year(date)
gen byte cal_month=month(date)
keep if inrange(forecast_year, `first_forecast', `last_forecast')
keep forecast_year cal_month alt_name
duplicates drop
isid forecast_year cal_month alt_name
bysort forecast_year cal_month: assert _N==15
merge 1:1 forecast_year cal_month alt_name using `observed_monthly', assert(master match) generate(obs_match)
gen byte observed_cell=(obs_match==3)
bysort forecast_year cal_month: egen byte month_has_observed=max(observed_cell)
bysort forecast_year cal_month: egen double total_observed=total(observed_trips)
replace observed_trips=0 if missing(observed_trips) & month_has_observed
replace total_observed=. if !month_has_observed
gen double observed_share=observed_trips/total_observed if total_observed>0
drop obs_match observed_cell
save `observed_monthly', replace

* Cross observed months with successful year-model pairs. A missing forecast
* month remains missing instead of silently receiving zero predictions.
use "$output_dir\rolling_forecast_species.dta", clear
keep forecast_year training_end model forecast_cases
duplicates drop
isid forecast_year model
joinby forecast_year using `observed_monthly'
merge 1:1 forecast_year model cal_month alt_name using "$output_dir\rolling_forecast_monthly.dta", ///
    assert(master match) generate(pred_match)
gen byte month_has_predicted=(pred_match==3)
drop pred_match
gen byte comparable_month=month_has_observed & month_has_predicted & total_observed>0 & total_predicted>0 ///
    & !missing(total_observed, total_predicted)

* Raw trip errors retain cutoff-year totals. No observed-total rescaling is used.
gen double trip_error=predicted_trips-observed_trips if comparable_month
gen double abs_trip_error=abs(trip_error)
gen double sq_trip_error=trip_error^2
gen double pct_trip_error=100*trip_error/observed_trips if comparable_month & observed_trips>0
gen double share_error=predicted_share-observed_share if comparable_month
gen double abs_share_error=abs(share_error)
gen double sq_share_error=share_error^2
gen double share_error_pp=100*share_error
sort forecast_year model cal_month alt_name
format predicted_trips observed_trips trip_error %15.0fc
format predicted_share observed_share share_error %9.4f
save "$output_dir\rolling_validation_monthly.dta", replace
export delimited using "$output_dir\rolling_validation_monthly.csv", replace

* One row per forecast-year/model/month: errors across the 15 alternatives.
preserve
collapse (mean) mae_trip=abs_trip_error mse_trip=sq_trip_error mae_share=abs_share_error mse_share=sq_share_error ///
    (sum) sum_abs_trip=abs_trip_error sum_abs_share=abs_share_error ///
    (firstnm) total_predicted total_observed comparable_month, by(forecast_year training_end model cal_month)
gen double rmse_trip=sqrt(mse_trip)
gen double rmse_share=sqrt(mse_share)
gen double mae_share_pp=100*mae_share
gen double rmse_share_pp=100*rmse_share
gen double tvd=.5*sum_abs_share if comparable_month
gen double wape_trip=100*sum_abs_trip/total_observed if comparable_month
drop mse_trip mse_share sum_abs_trip sum_abs_share
save "$output_dir\rolling_validation_monthly_metrics.dta", replace
export delimited using "$output_dir\rolling_validation_monthly_metrics.csv", replace
restore

* Species-specific performance across comparable months and forecast years.
preserve
collapse (count) n_months=share_error (mean) mae_trip=abs_trip_error mse_trip=sq_trip_error ///
    mae_share=abs_share_error mse_share=sq_share_error, by(model alt_name)
gen double rmse_trip=sqrt(mse_trip)
gen double rmse_share=sqrt(mse_share)
gen double mae_share_pp=100*mae_share
gen double rmse_share_pp=100*rmse_share
drop mse_trip mse_share
save "$output_dir\rolling_monthly_accuracy_species.dta", replace
export delimited using "$output_dir\rolling_monthly_accuracy_species.csv", replace
restore

* Combined cod+haddock: sum species predictions/outcomes, retaining the
* all-species monthly denominators. Never sum marginal confidence bounds.
keep if inlist(alt_name, "atlanticcod", "haddock")
collapse (sum) predicted_trips observed_trips (firstnm) total_predicted total_observed ///
    comparable_month month_has_predicted month_has_observed forecast_cases, ///
    by(forecast_year training_end model cal_month)
replace predicted_trips=. if !month_has_predicted
replace observed_trips=. if !month_has_observed
gen str32 alt_name="cod_haddock"
gen double predicted_share=predicted_trips/total_predicted if total_predicted>0
gen double observed_share=observed_trips/total_observed if total_observed>0
gen double trip_error=predicted_trips-observed_trips if comparable_month
gen double abs_trip_error=abs(trip_error)
gen double sq_trip_error=trip_error^2
gen double share_error=predicted_share-observed_share if comparable_month
gen double abs_share_error=abs(share_error)
gen double sq_share_error=share_error^2
gen double share_error_pp=100*share_error
save "$output_dir\rolling_validation_monthly_cod_haddock.dta", replace
export delimited using "$output_dir\rolling_validation_monthly_cod_haddock.csv", replace
preserve
collapse (count) n_months=share_error (mean) mae_trip=abs_trip_error mse_trip=sq_trip_error ///
    mae_share=abs_share_error mse_share=sq_share_error, by(model)
gen double rmse_trip=sqrt(mse_trip)
gen double rmse_share=sqrt(mse_share)
gen double mae_share_pp=100*mae_share
gen double rmse_share_pp=100*rmse_share
drop mse_trip mse_share
save "$output_dir\rolling_monthly_accuracy_cod_haddock.dta", replace
export delimited using "$output_dir\rolling_monthly_accuracy_cod_haddock.csv", replace
restore
append using "$output_dir\rolling_validation_monthly.dta"
tempfile plot_monthly
save `plot_monthly', replace

*===============================================================================
* F. MONTHLY COMPARISON PLOTS: SHARES AND TRIPS, PANELS BY FORECAST YEAR
*===============================================================================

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
                  observed_trips_lb observed_trips_ub) 		  ///
        keep(1 3) nogen

    * Restrict to forecast years and current species
    keep if year >= 2017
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
	
    label variable pred_model_1 "MNL"

    *---------------------------------------------------------------------------
    * Plot
    *---------------------------------------------------------------------------

    twoway ///
        (scatter pred_model_1 month_plot, ///
            mcolor(blue) ///
            msize(small)) ///
      (rcap observed_share_lb observed_share_ub month1 if cell_tag, ///
            lcolor(red) ) ///
        (scatter observed_share_boot_mean month1 if cell_tag, ///
            mcolor(red) ///
            msize(small)), ///
        by(panel_year, ///
            cols(3) ///
            note("") ///
            title("`=species_label[1]'")      legend( ///
            position(6) ///
            span)) ///
    legend( ///
        order( ///
            1 "Model prediction" ///
            2 "Observed MRIP bootstrap mean" ///
            3 "95% bootstrap interval") ///
        rows(1) ///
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

keep if year>=2017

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

	
    label variable pred_model_1 "MNL"

*===============================================================================
* 5. PLOT COMBINED COD AND HADDOCK SHARE
*===============================================================================
local vars pred_model_1 predicted_trips observed_trips_point observed_trips_se observed_trips_lb observed_trips_ub observed_share_point observed_share_se observed_share_lb observed_share_ub observed_share_ub observed_trips_boot_mean observed_share_boot_mean predicted_share

foreach v of local vars{
	replace `v'=. if `v'==0
}

twoway ///
    (scatter pred_model_1 month_plot, ///
        mcolor(blue) ///
        msize(small)) ///
    (scatter observed_share_point month1 if cell_tag, ///
        mcolor(red) ///
        msize(small)) ///
    (rcap observed_share_lb observed_share_ub month1 if cell_tag, ///
        lcolor(red) ), ///
    by(panel_year, ///
        cols(3) ///
        note("") ///
        title("Combined cod and haddock share", size(medium)) ///
        legend( ///
            position(6) ///
            span)) ///
    legend( ///
        order( ///
            1 "Model prediction" ///
            2 "Observed MRIP bootstrap mean" ///
            3 "95% bootstrap interval") ///
        rows(1) ///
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

keep if year>=2017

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

    label variable pred_model_1 "MNL"

local vars pred_model_1 observed_trips_boot_mean observed_trips_lb observed_trips_ub
foreach v of local vars{
	replace `v'=. if `v'==0
}

twoway ///
    (scatter pred_model_1 month_plot, ///
        mcolor(blue) ///
        msize(small)) ///
     (scatter observed_trips_boot_mean month1 if cell_tag, ///
        mcolor(red) ///
        msize(small)) ///
    (rcap observed_trips_lb observed_trips_ub month1 if cell_tag, ///
        lcolor(red)), ///
    by(species_label panel_year, ///
        cols(3) ///
        note("") ///
        legend( ///
            position(6) ///
            span)) ///
    legend( ///
        order( ///
            1 "Model prediction" ///
            2 "Observed MRIP bootstrap mean" ///
            3 "Observed MRIP 95% bootstrap interval") ///
        rows(1) ///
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

keep if year>=2017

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

    label variable pred_model_1 "MNL"

	local vars pred_model_1 observed_trips_boot_mean observed_trips_lb observed_trips_ub
foreach v of local vars{
	replace `v'=. if `v'==0
}

*===============================================================================
* 5. PLOT COMBINED COD AND HADDOCK SHARE
*===============================================================================
twoway ///
    (scatter pred_model_1 month_plot, ///
        mcolor(blue) ///
        msize(small)) ///
      (scatter observed_trips_boot_mean month1 if cell_tag, ///
        mcolor(red) ///
        msize(small)) ///
    (rcap observed_trips_lb observed_trips_ub month1 if cell_tag, ///
        lcolor(red) ), ///
    by(panel_year, ///
        cols(3) ///
        note("") ///
        title("Combined cod and haddock trips", size(medium)) ///
        legend( ///
            position(6) ///
            span)) ///
    legend( ///
        order( ///
            1 "Model prediction" ///
            2 "Observed MRIP bootstrap mean" ///
            3 "Observed MRIP 95% bootstrap interval") ///
        rows(1) ///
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


	
	
*===============================================================================
* FULL-SAMPLE MNL: 2010–2025, FOR SUBSEQUENT COUNTERFACTUAL ANALYSIS
*===============================================================================

* Regulations must contain all 16 fisheries for each candidate mode.
use "$output_dir\daily_rec_regulations_2010_2025_mode.dta", clear
keep state mode date alt_name open
assert inlist(mode, 4, 5, 7)
isid state date mode alt_name
bysort state date mode: assert _N==16
bysort state date: assert _N==48
assert inlist(open, 0, 1)

tempfile regs
save `regs', replace

* Start with one row per observed trip.
use "$output_dir\trip_data.dta", clear
assert inlist(state, "ME", "NH", "MA") if area_s=="WGOM"
replace prim1_common=prim2_common if prim1_common=="" & prim2_common!=""

gen byte in_sample=(inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
    inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
    inlist(prim1_common, "summerflounder", "tautog", "bluefintuna", "yellowfintuna", "winterflounder")) ///
    & inlist(mode, 4, 5, 7) & area_s=="WGOM"

* Wave-4 test. Switch to the full period after rebuilding availability for all dates.
keep if in_sample & year==2025 & date>=td(14jul2025) & wave==4
* keep if in_sample & inrange(year, 2010, 2025)

assert _N>0
assert year==year(date)
assert !missing(psu_id, strat_id, id_code, state, mode, date, year, wp_int)
assert wp_int>0

rename mode observed_mode
isid year state strat_id psu_id id_code
egen long group=group(year state strat_id psu_id id_code)

* Bring in fishery × mode rows for each trip's state and date.
capture drop open
joinby state date using `regs', unmatched(master)
assert _merge==3
drop _merge

drop if mode==7 & observed_mode!=7

gen byte choice = (prim1_common==alt_name & observed_mode==mode)
gen str32 alt_key = alt_name+"_"+string(mode)
encode alt_key, gen(alt)

isid group alt
bysort group: assert _N==cond(observed_mode==7, 48, 32)
bysort group: egen byte n_choice = total(choice)
assert n_choice==1
drop n_choice

* GLM inputs. mode_fx2 comes from the candidate mode on each row.
merge m:1 alt_name using "$output_dir\trip_cost_species_codes.dta", ///
    keep(master match) generate(cost_code_match)
assert cost_code_match==3
drop cost_code_match

destring area_x, replace
clonevar mode_fx2=mode
capture confirm variable st
if _rc {
    gen int st=cond(state=="ME", 23, cond(state=="MA", 25, 33))
}
assert (state=="ME" & st==23) | (state=="MA" & st==25) | (state=="NH" & st==33)
assert !missing(primary_target, mode_fx2, area_x, st)

* If you exported the cost estimation support file, check it before scoring.
* merge m:1 alt_name mode_fx2 using "$output_dir\trip_cost_mode_support.dta", ///
*     keep(master match) nogen
* tabulate alt_name mode if missing(cost_cell_n)
* assert !missing(cost_cell_n)

estimates use "$output_dir\trip_cost_model.ster"
predict double predicted_cost, mu
assert predicted_cost>0 & predicted_cost<.
gen double predicted_cost100=predicted_cost/100

* Use the actual filename of your pooled WGOM export.
* Its unique key must be date × candidate mode × fishery.
merge m:1 date mode alt_name using "$output_dir\availability_mode.dta", ///
    keep(master match)  generate(avail_match)

tabulate mode avail_match, missing
tabulate mode choice if missing(catch_avail_14d), missing
gen byte catch_avail_missing=missing(catch_avail_14d)
browse if avail_match==1

preserve
gen byte matched = (avail_match==3)
collapse (max) matched (sum) n_chosen=choice, by(date mode alt_name)

format date %td
tabulate mode matched, row
list date mode alt_name n_chosen if matched==0 & n_chosen>0, sepby(mode)
restore

preserve
gen byte matched = (avail_match==3)
collapse (max) matched, by(date mode alt_name)
collapse (sum) n_matched=matched, by(date mode)

format date %td
tabulate mode if n_matched==0
list date mode n_matched if n_matched==0, sepby(mode)
restore



preserve
use "$output_dir/catch_per_trip_data.dta", clear

egen long svy_strat = group(year wave state strat_id)
egen long svy_psu = group(year wave state strat_id psu_id)
svyset svy_psu [pweight=wp_int], strata(svy_strat) singleunit(certainty)

foreach s in haddock blackseabass {
    local d = td(05jul2025)
    if "`s'"=="blackseabass" local d = td(27aug2025)

    gen byte audit_domain = inrange(date, `d'-14, `d'-1) & mode==4 & ///
        area_s=="WGOM" & (prim1_common=="`s'" | prim2_common=="`s'")

    display as text "`s', headboat, " %td `d'
    count if audit_domain
    count if audit_domain & !missing(catch_`s', wp_int, svy_strat, svy_psu) & wp_int>0

    if r(N)>0 {
        capture noisily svy, subpop(audit_domain): mean catch_`s'
        local rc = _rc
        display as text "Survey estimation return code = `rc'"
    }

    drop audit_domain
}
restore




drop avail_match
	
	
	
tabulate alt_name avail_match, missing
drop avail_match
replace catch_avail_14d=0 if missing(catch_avail_14d)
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


use "$output_dir\choice_data_master15.dta", clear
keep if inrange(year, 2010, 2025)

* Verify full-series coverage and complete choice sets
quietly summarize year, meanonly
assert r(min)==2010 & r(max)==2025
tabulate year if choice==1

isid group alt
bysort group: assert _N==15
bysort group: egen byte nchoice_check=total(choice)
assert nchoice_check==1
drop nchoice_check

assert !missing(open, catch_avail_14d, predicted_cost100, survey_psu)
local missing_catch_zero=1

*-------------------------------------------------------------------------------
* Re-screen opening effects using the full sample
*-------------------------------------------------------------------------------

screen_open_hierarchy, minregs(2) mincases(50) minchoices(3) ///
    minyears(0) minpsus(0) minstrata(0) minoverlapcases(10)

local full_open_species_vars `r(speciesvars)'
local full_open_species_names `r(speciesnames)'
local full_open_month_vars `r(monthvars)'
local full_open_month_species `r(monthspecies)'
local full_open_month_numbers `r(monthnumbers)'
local full_open_anchor `r(reference)'
local full_open_pool `r(pooledspecies)'
local full_refmonth_species `r(refmonthspecies)'
local full_refmonths `r(refmonths)'

*-------------------------------------------------------------------------------
* Re-screen ordinary species x state, mode, and month controls
*-------------------------------------------------------------------------------

screen_alt_interactions, cell(state_id) prefix(ast) celltag(state) mincases(100) minchoices(10)
local full_altstate_vars `r(varlist)'

screen_alt_interactions, cell(mode_id) prefix(ad) celltag(mode) mincases(100) minchoices(10)
local full_altmode_vars `r(varlist)'

screen_alt_interactions, cell(cal_month) prefix(am) celltag(mnth) mincases(50) minchoices(5)
local full_altmonth_vars `r(varlist)'

local full_model_vars open_pool `full_open_species_vars' `full_open_month_vars' ///
    `full_altstate_vars' `full_altmode_vars' `full_altmonth_vars' catch_avail_14d predicted_cost100

*-------------------------------------------------------------------------------
* Estimate and save the full-sample model
*-------------------------------------------------------------------------------

nlogit choice `full_model_vars' [pweight=wp_int] ///
                || species_group17: || alt:, case(group) vce(cluster survey_psu) ///
                difficult technique(bfgs 10 nr 5) iterate(100)	
	
asclogit choice `full_model_vars' [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster survey_psu)

if e(converged)!=1 {
    di as error "Full-sample MNL did not converge; estimates were not saved."
    exit 430
}

estimates store mnl_full_2010_2025
estimates save "$output_dir\mnl_full_2010_2025.ster", replace

* Save prepared data, including generated regressors and estimation-sample flag
gen byte full_estimation_sample=e(sample)
save "$output_dir\mnl_full_2010_2025_data.dta", replace

*-------------------------------------------------------------------------------
* Save the specification and opening-variable definitions for later use
*-------------------------------------------------------------------------------

file open fullspec using "$output_dir\mnl_full_2010_2025_specification.txt", write replace
file write fullspec "Training years: 2010–2025" _n
file write fullspec "Regressors: `full_model_vars'" _n
file write fullspec "Supported pool anchor: `full_open_anchor'" _n
file write fullspec "Pooled opening species: `full_open_pool'" _n
file write fullspec "Direct species variables: `full_open_species_vars'" _n
file write fullspec "Direct species names (same order): `full_open_species_names'" _n
file write fullspec "Monthly opening variables: `full_open_month_vars'" _n
file write fullspec "Monthly species (same order): `full_open_month_species'" _n
file write fullspec "Monthly numbers (same order): `full_open_month_numbers'" _n
file write fullspec "Reference-month species: `full_refmonth_species'" _n
file write fullspec "Reference months (same order): `full_refmonths'" _n
file close fullspec	
	
*Generate results table
estimates use "$output_dir\mnl_full_2010_2025.ster"

* Inspect available stored diagnostics.
ereturn list

* asclogit stores the number of choice occasions in e(N_case).
local n_choices=e(N_case)
local ll0=e(ll_0)
local ll=e(ll)
local k=e(rank)

* Guard against unavailable stored results.
if missing(`n_choices', `ll', `k') {
    di as error "Required diagnostics are missing; inspect ereturn list."
    exit 498
}

estadd scalar n_choices=`n_choices', replace
estadd scalar ll_null=`ll0', replace
estadd scalar mcfadden_r2=1-(`ll'/`ll0'), replace
estadd scalar model_aic=-2*`ll'+2*`k', replace

* BIC uses independent choice occasions rather than alternative-level rows.
estadd scalar model_bic=-2*`ll'+ln(`n_choices')*`k', replace

estimates store RP_model


* Readable species names.
local name_acadianredfish "Acadian redfish"
local name_atlanticcod "Atlantic cod"
local name_blackseabass "Black sea bass"
local name_bluefish "Bluefish"
local name_blueshark "Blue shark"
local name_haddock "Haddock"
local name_littletunny "Little tunny"
local name_pollock "Pollock"
local name_scup "Scup"
local name_shortfinmako "Shortfin mako"
local name_stripedbass "Striped bass"
local name_summerflounder "Summer flounder"
local name_tautog "Tautog"
local name_tuna "Tuna"
local name_winterflounder "Winter flounder"

local months January February March April May June July August September October November December

* Verify these against the state_id coding used in estimation.
local state1 "Massachusetts"
local state2 "Maine"
local state3 "New Hampshire"

* Your model uses mode 1=for-hire and mode 2=private.
local mode1 "For-hire"
local mode2 "Private"

matrix B=e(b)
local coefficients : colfullnames B

local labels
local common
local opening
local deviations
local states
local modes
local monthsvars
local constants

foreach full of local coefficients {

    local colon=strpos("`full'", ":")
    local eq=substr("`full'", 1, `colon'-1)
    local v=substr("`full'", `colon'+1, .)
    local label "`v'"

    if "`v'"=="catch_avail_14d" {
        local label "Expected catch per trip"
        local common `common' `full'
    }
    else if "`v'"=="predicted_cost100" {
        local label "Trip cost ($100)"
        local common `common' `full'
    }
    else if "`v'"=="open_pool" {
        local label "Retention open: pooled species"
        local opening `opening' `full'
    }
    else if regexm("`v'", "^osp_([a-z0-9]+)$") {
        local sp=regexs(1)
        local label "`name_`sp'': retention open"
        local opening `opening' `full'
    }
    else if regexm("`v'", "^omdev_([a-z0-9]+)_m([0-9]+)$") {
        local sp=regexs(1)
        local mm=real(regexs(2))
        local monthname : word `mm' of `months'
        local label "`name_`sp'': `monthname' opening deviation"
        local deviations `deviations' `full'
    }
    else if regexm("`v'", "^ast_([a-z0-9]+)_state([0-9]+)$") {
        local sp=regexs(1)
        local cell=regexs(2)
        local label "`name_`sp'': `state`cell''"
        local states `states' `full'
    }
    else if regexm("`v'", "^ad_([a-z0-9]+)_mode([0-9]+)$") {
        local sp=regexs(1)
        local cell=regexs(2)
        local label "`name_`sp'': `mode`cell''"
        local modes `modes' `full'
    }
    else if regexm("`v'", "^am_([a-z0-9]+)_mnth([0-9]+)$") {
        local sp=regexs(1)
        local mm=real(regexs(2))
        local monthname : word `mm' of `months'
        local label "`name_`sp'': `monthname'"
        local monthsvars `monthsvars' `full'
    }
    else if "`v'"=="_cons" {
        local label "`name_`eq'': constant"
        local constants `constants' `full'
    }
    else {
        di as error "Unclassified coefficient: `full'"
        exit 498
    }

    local labels `"`labels' `full' "`label'""'
}

* Section headings are inserted before the first coefficient in each block.
* Select any combination, in the desired display order.
local sections common opening deviations
* Full table:
* local sections common opening deviations states modes monthsvars constants

local heading_common "Catch and cost"
local heading_opening "Opening effects"
local heading_deviations "Monthly opening deviations"
local heading_states "State interactions"
local heading_modes "Fishing-mode interactions"
local heading_monthsvars "Month interactions"
local heading_constants "Species constants"

local selected_vars
local headings

foreach block of local sections {
    local blockvars ``block''
    if "`blockvars'"!="" {
        local selected_vars `selected_vars' `blockvars'
        local first : word 1 of `blockvars'
        local headings `"`headings' `first' "`heading_`block''""'
    }
}

preserve
use "$output_dir\mnl_full_2010_2025_data.dta", clear
keep state state_id
duplicates drop
sort state_id
list, noobs
restore

esttab RP_model using "$output_dir\fishery_choice_results_labeled.rtf", replace ///
    cells("b(star fmt(3)) se(par fmt(3))") ///
    collabels("Coefficient" "SE") ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    keep(`selected_vars') order(`selected_vars') ///
    coeflabels(`labels') refcat(`headings', nolabel) ///
    eqlabels(none) nonumbers nomtitles ///
    stats(N n_choices ll ll_null mcfadden_r2 model_aic model_bic, ///
          fmt(%12.0fc %12.0fc %15.2fc %15.2fc %9.3f %15.2fc %15.2fc) ///
          labels("Alternative-level observations" "Choice occasions" ///
                 "Log likelihood" "Null log likelihood" "McFadden's pseudo R-squared" ///
                 "AIC" "BIC")) ///
    title("Revealed-preference fishery-choice model") ///
    addnotes("Standard errors in parentheses. * p<0.10; ** p<0.05; *** p<0.01." ///
             "Only selected coefficient sections are displayed; diagnostics describe the full model." ///
             "Species-specific opening coefficients replace the pooled opening coefficient." ///
             "Monthly opening deviations are added to the corresponding species opening coefficient." ///
             "BIC uses the number of choice occasions.")
			 
			 
			 
			