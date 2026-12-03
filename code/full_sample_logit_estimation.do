

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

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
drop alt_name 
rename alt_key alt_name
*browse if avail_match==1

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


drop avail_match
	
	
*replace catch_avail_14d=0 if missing(catch_avail_14d)
*assert !missing(catch_avail_14d, predicted_cost100)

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

/*
* Preserve the seven-nest membership in the supplied code.
nlogitgen species_group17=alt_name( ///
    ground: atlanticcod | haddock | pollock | acadianredfish, ///
    benthic: summerflounder | winterflounder | tautog, ///
    seabass: blackseabass | scup, ///
    pelagic: stripedbass | bluefish | littletunny, ///
    shark: blueshark, mako: shortfinmako, tuna: bluefintuna | yellowfintuna)
assert !missing(species_group17)

* Singleton nests have no separately identified dissimilarity parameter.
constraint define 901 [shark_tau]_cons=1
constraint define 902 [mako_tau]_cons=1
constraint define 903 [tuna_tau]_cons=1
*/



compress
save "$output_dir\choice_data_master15.dta", replace


use "$output_dir\choice_data_master15.dta", clear
keep if inrange(year, 2010, 2025)

* Verify full-series coverage and complete choice sets
quietly summarize year, meanonly
assert r(min)==2010 & r(max)==2025
tabulate year if choice==1

isid group alt
*bysort group: assert _N==15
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
/*
nlogit choice `full_model_vars' [pweight=wp_int] ///
                || species_group17: || alt:, case(group) vce(cluster survey_psu) ///
                difficult technique(bfgs 10 nr 5) iterate(100)	
	*/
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
			 
			 