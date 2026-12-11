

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
        [ONLYSPECIES(string) MINREGS(integer 2) MINCASES(integer 50) ///
         MINCHOICES(integer 3) MINYEARS(integer 0) MINPSUS(integer 0) ///
         MINSTRATA(integer 0) MINOVERLAPCASES(integer 10)]


    confirm string variable `species'
    assert inlist(`open', 0, 1)
    assert !missing(`species', `month', state, mode1, date, year, strat_id, psu_id, group, choice)
    assert inlist(choice, 0, 1)

    local open_vars
    local open_species_list
    local open_month_list

    tempvar case_tag mode_case_tag reg_tag year_tag psu_tag overlap_tag ///
        n_open_sm n_closed_sm

    * One support count per choice occasion, species, month, and status.
    quietly egen byte `case_tag'=tag(group `species' `month' `open')

    * One support count per choice occasion and candidate mode.
    quietly egen byte `mode_case_tag'=tag(group `species' `month' `open')

    * Unique regulatory records, years, and survey PSUs.
    quietly egen byte `reg_tag'=tag(`species' `month' date `open')
    quietly egen byte `year_tag'=tag(`species' `month' `open' year)
    quietly egen byte `psu_tag'=tag(`species' `month' `open' year strat_id psu_id)

    quietly bysort `species' `month': ///
        egen long `n_open_sm'=total(`mode_case_tag'==1 & `open'==1)
    quietly bysort `species' `month': ///
        egen long `n_closed_sm'=total(`mode_case_tag'==1 & `open'==0)
    quietly egen byte `overlap_tag'=tag(`species' `month' state mode1)

    quietly levelsof `species', local(species_values)

    foreach s of local species_values {
        if "`onlyspecies'"!="" {
            local wanted : list s in onlyspecies
            if !`wanted' continue
        }

        quietly levelsof `month' if `species'=="`s'", local(month_values)

        foreach m of local month_values {
            forvalues z=0/1 {
                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z' & `case_tag'==1
                local cases`z'=r(N)

                quietly count if `species'=="`s'" & `month'==`m' &  `open'==`z' & choice==1
                local choices`z'=r(N)

                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z' & `reg_tag'==1
                local regs`z'=r(N)

                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z' & `year_tag'==1
                local years`z'=r(N)

                quietly count if `species'=="`s'" & `month'==`m' & `open'==`z' & `psu_tag'==1
                local psus`z'=r(N)
            }

            quietly count if `species'=="`s'" & `month'==`m' & ///
                `overlap_tag'==1 & `n_open_sm'>=`minoverlapcases' & `n_closed_sm'>=`minoverlapcases'
            local overlap_strata=r(N)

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
                quietly generate byte `newvar'= ///
                    (`species'=="`s'" & `month'==`m' & `open'==1)
                label variable `newvar' "`s': open in month `m'"

                local open_vars `open_vars' `newvar'
                local open_species_list `open_species_list' `s'
                local open_month_list `open_month_list' `m'
            }
            else {
                di as text "Excluded: `s', month `m'; failed:`reasons'"
            }
        }
    }

    return local varlist "`open_vars'"
    return local specieslist "`open_species_list'"
    return local monthlist "`open_month_list'"
end

*===============================================================================
* OPENING EFFECTS: DIRECT SPECIES SLOPES + POOL + COD/HADDOCK MONTH DEVIATIONS
*===============================================================================

capture program drop screen_open_hierarchy
program define screen_open_hierarchy, rclass
    version 17
    syntax, [MINREGS(integer 2) MINCASES(integer 50) ///
        MINCHOICES(integer 5) MINYEARS(integer 0) MINPSUS(integer 0) ///
        MINSTRATA(integer 0) MINOVERLAPCASES(integer 0)]

    tempvar annual_cell
    quietly generate byte `annual_cell'=1

    screen_species_month_open, species(species_name) month(`annual_cell') open(open) ///
        minregs(`minregs') mincases(`mincases') minchoices(`minchoices') ///
        minyears(`minyears') minpsus(`minpsus') minstrata(`minstrata') ///
        minoverlapcases(`minoverlapcases')

    local annual_candidates `r(varlist)'
    local annual_species `r(specieslist)'
    local n : word count `annual_species'

    if `n'==0 {
        di as error "No species passes annual opening support."
        exit 498
    }

    * Select a supported pooled reference species, preferring one other than cod or haddock.
    local reference
    local best=-1

    forvalues pass=1/2 {
        if "`reference'"!="" continue
        foreach sp of local annual_species {
            if `pass'==1 & inlist("`sp'", "atlanticcod", "haddock") continue

            quietly count if species_name=="`sp'" & open==0 & choice==1
            local n0=r(N)
            quietly count if species_name=="`sp'" & open==1 & choice==1
            local support=min(`n0', r(N))

            if `support'>`best' {
                local best=`support'
                local reference `sp'
            }
        }
    }

    local species_vars
    local species_names

    forvalues q=1/`n' {
        local old : word `q' of `annual_candidates'
        local sp  : word `q' of `annual_species'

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

    * The pool includes unsupported species and the supported reference species.
    capture drop open_pool
    quietly generate byte open_pool=open
    foreach sp of local species_names {
        quietly replace open_pool=0 if species_name=="`sp'"
    }
    label variable open_pool "Opening effect for pooled species"

    quietly levelsof species_name, local(all_species) clean
    local pooled_species : list all_species - species_names

    * Screen monthly deviations only for cod and haddock.
    screen_species_month_open, species(species_name) month(cal_month) open(open) ///
        onlyspecies("atlanticcod haddock") ///
        minregs(`minregs') mincases(`mincases') minchoices(`minchoices') ///
        minyears(`minyears') minpsus(`minpsus') minstrata(`minstrata') ///
        minoverlapcases(`minoverlapcases')

    local candidate_vars `r(varlist)'
    local candidate_species `r(specieslist)'
    local candidate_months `r(monthlist)'
    local nc : word count `candidate_vars'

    local monthly_vars
    local monthly_species
    local monthly_months
    local refmonth_species
    local refmonths

    foreach sp in atlanticcod haddock {
        local base_month
        local best=-1

        forvalues q=1/`nc' {
            local ss : word `q' of `candidate_species'
            local mm : word `q' of `candidate_months'
            if "`ss'"!="`sp'" continue

            quietly count if species_name=="`sp'" & cal_month==`mm' & ///
                open==0 & choice==1
            local n0=r(N)
            quietly count if species_name=="`sp'" & cal_month==`mm' & ///
                open==1 & choice==1
            local support=min(`n0', r(N))

            if `support'>`best' {
                local best=`support'
                local base_month `mm'
            }
        }

        if "`base_month'"!="" {
            local refmonth_species `refmonth_species' `sp'
            local refmonths `refmonths' `base_month'
        }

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
                label variable `v' "`sp': opening deviation in month `mm'"
                local monthly_vars `monthly_vars' `v'
                local monthly_species `monthly_species' `sp'
                local monthly_months `monthly_months' `mm'
            }
        }
    }

    return local speciesvars "`species_vars'"
    return local speciesnames "`species_names'"
    return local pooledspecies "`pooled_species'"
    return local monthvars "`monthly_vars'"
    return local monthspecies "`monthly_species'"
    return local monthnumbers "`monthly_months'"
    return local reference "`reference'"
    return local refmonthspecies "`refmonth_species'"
    return local refmonths "`refmonths'"
end


*species-by-state/month screener
capture program drop screen_species_cell_interactions
program define screen_species_cell_interactions, rclass
    version 17
    syntax, CELL(varname numeric) PREFIX(name) CELLTAG(name) ///
        [MINCASES(integer 50) MINCHOICES(integer 10)]

    assert !missing(group, species_name, `cell', choice)
    local interaction_vars

    tempvar case_tag
    quietly egen byte `case_tag'=tag(group species_name)

    quietly levelsof species_name, local(species_values)

    foreach sp of local species_values {
        quietly levelsof `cell' if species_name=="`sp'", local(cells)
        local supported_cells

        foreach c of local cells {
            quietly count if species_name=="`sp'" & `cell'==`c' & `case_tag'==1
            local n_cases=r(N)

            quietly count if species_name=="`sp'" & `cell'==`c' & choice==1
            local n_chosen=r(N)

			quietly count if species_name=="`sp'" & `cell'==`c' & choice==0
            local n_nonchosen=r(N)
			
            if `n_cases'>=`mincases' & `n_chosen'>=`minchoices' & `n_nonchosen'>=`minchoices' {
                local supported_cells `supported_cells' `c'
				di "`prefix': including `sp', `celltag'=`c'; cases=`n_cases', chosen=`n_chosen', non-chosen=`n_nonchosen'"

            }
            else {
                di as text "`prefix': excluding `sp', `celltag'=`c'; cases=`n_cases', chosen=`n_chosen', non-chosen=`n_nonchosen'"
            }
        }

        local nsupported : word count `supported_cells'

        if `nsupported'>=2 {
            * Omit the supported cell with the most chosen trips as the reference.
            local base_cell
            local base_nchosen=-1

            foreach c of local supported_cells {
                quietly count if species_name=="`sp'" & `cell'==`c' & choice==1
                if r(N)>`base_nchosen' {
                    local base_nchosen=r(N)
                    local base_cell `c'
                }
            }

            foreach c of local supported_cells {
                if "`c'"=="`base_cell'" continue

                local v `prefix'_`sp'_`celltag'`c'
                if strlen("`v'")>32 {
                    di as error "Generated variable name exceeds 32 characters: `v'"
                    exit 198
                }

                capture drop `v'
                quietly generate byte `v'=(species_name=="`sp'" & `cell'==`c')
                label variable `v' "`sp': `celltag' `c' relative to `base_cell'"
                local interaction_vars `interaction_vars' `v'
            }
        }
    }

    return local varlist "`interaction_vars'"
end




*=========================
* FULL-SAMPLE MNL: 2010-2025
*=========================

* Regulations must contain all fisheries for each candidate mode.
use "$output_dir\daily_rec_regulations_2010_2025_mode.dta", clear
keep state mode1 date alt_name open
assert inlist(mode1, "pr", "fh")
isid state date mode1 alt_name
assert inlist(open, 0, 1)
drop if mode1=="sh"
drop if inlist(alt_name,"acadianredfish", "silverhake", "cusk", "pollock")	
drop if inlist(alt_name,"littletunny_bonito", "scup", "summerflounder") & inlist(mode1, "fh")
drop if inlist(alt_name, "shortfinmako") & inlist(mode1, "pr")

tempfile regs
save `regs', replace

* Start with one row per observed trip.
use "$output_dir\trip_data.dta", clear
rename month1 month
assert inlist(state, "ME", "NH", "MA") if area_s=="WGOM"
replace prim1_common=prim2_common if prim1_common=="" & prim2_common!=""
drop if mode1=="sh"

assert !missing(psu_id, strat_id, id_code, state, mode1, date, year, wp_int)

rename mode1 observed_mode
isid year state strat_id psu_id id_code
egen long group=group(year state strat_id psu_id id_code)

gen byte weekend = inlist(dow(date), 0, 6) if !missing(date)
label define weekend_lbl 0 "Weekday" 1 "Weekend"
label values weekend weekend_lbl

gen kod2=1 if weekend==1
mvencode kod2, mv(0)

* Bring in fishery × mode rows for each trip's state and date.
capture drop open
joinby state date using `regs', unmatched(master)
assert _merge==3
drop _merge

gen byte choice = (prim1_common==alt_name & observed_mode==mode1)
clonevar species_name = alt_name
gen str32 alt_key = alt_name+"_"+mode1
encode alt_key, gen(alt)

drop if mode1=="pr" & observed_mode=="fh"
drop if mode1=="fh" & observed_mode=="pr"

* Keep all observations but mark in sample
* Trips occurring between march1 and march 14 must be excluded from sample b/c we can't estimate 
* lagged availability for this period across the entire study area 

gen in_sample=(inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(prim1_common, "blueshark", "haddock", "redpolshakecusk", "scup") | ///
                    inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder")) &  inlist(mode1, "pr") & area_s=="WGOM" & !(month==3 & day1<=14)
					
replace in_sample	=1 if (inlist(prim1_common, "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(prim1_common, "blueshark", "haddock", "shortfinmako", "redpolshakecusk") | ///
                    inlist(prim1_common, "stripedbass", "tautog", "winterflounder")) &  inlist(mode1, "fh") & area_s=="WGOM" & !(month==3 & day1<=14)	

keep if in_sample


bysort group: assert _N==cond(observed_mode=="pr" , 14, 12)
bysort group: egen byte n_choice = total(choice)
assert n_choice==1 if in_sample
drop n_choice
gen byte gom=1 if area_s=="WGOM"
mvencode gom, mv(0)

* GLM inputs. mode_fx2 comes from the candidate mode on each row.
merge m:1 alt_name using "$output_dir\trip_cost_species_codes.dta", ///
    keep(master match) generate(cost_code_match)
assert cost_code_match==3 


destring area_x, replace
gen byte mode2=cond(mode1=="fh",1,cond(mode1=="pr",2,.))

capture confirm variable st
if _rc {
    gen int st=cond(state=="ME", 23, cond(state=="MA", 25, 33))
}

assert (state=="ME" & st==23) | (state=="MA" & st==25) | (state=="NH" & st==33)
assert !missing(primary_target, mode1, mode2, area_x, st)

* merge m:1 alt_name mode_fx2 using "$output_dir\trip_cost_mode_support.dta", ///
*     keep(master match) nogen
* tabulate alt_name mode if missing(cost_cell_n)
* assert !missing(cost_cell_n)

estimates use "$output_dir\trip_cost_model.ster"
predict double predicted_cost, mu
assert predicted_cost>0 & predicted_cost<.
gen double predicted_cost100=predicted_cost/100

drop prim1_* area hrsf area_x boat_hrs dist gear mode_fx  mode

* Use the actual filename of your pooled WGOM export.
* Its unique key must be date × candidate mode × fishery.
merge m:1 date mode1 mode2 alt_name using "$output_dir\availability_mode.dta", ///
    keep(master match)  generate(avail_match)

tabulate mode1 avail_match, missing
tabulate mode1 choice if missing(catch_avail_14d), missing
gen byte catch_avail_missing=1 if (missing(catch_avail_14d) | catch_avail_14d_n==0)

bysort group: egen sum_missing=sum(catch_avail_missing)
drop sum

drop alt_name 
rename alt_key alt_name
tabulate mode1 choice if !missing(catch_avail_14d) & catch_avail_14d_n!=0, missing
sort group alt_name 


preserve
gen byte matched = (avail_match==3)
collapse (max) matched (sum) n_chosen=choice, by(date mode1 alt_name)

format date %td
tabulate mode1 matched, row
list date mode1 alt_name n_chosen if matched==0 & n_chosen>0, sepby(mode1)
restore

preserve
gen byte matched = (avail_match==3)
collapse (max) matched, by(date mode1 alt_name)
collapse (sum) n_matched=matched, by(date mode1)

format date %td
tabulate mode if n_matched==0
list date mode n_matched if n_matched==0, sepby(mode1)
restore

gen byte cal_month=month(date)
gen byte cal_day=day(date)

bysort group: assert wp_int==wp_int[1]
keep if in_sample & catch_avail_missing!=1

compress

keep if inrange(year, 2010, 2025)

isid group alt
*bysort group: assert _N==15
bysort group: egen byte nchoice_check=total(choice)
drop if nchoice_check==0 //days where there were only observed for-hire trips and no private trips 
assert nchoice_check==1 if in_sample
drop nchoice_check
assert !missing(wp_int, catch_avail_14d, predicted_cost100)

keep if in_sample

capture drop state_id cal_month
egen byte state_id=group(state)

* Distinguish PSUs reused across years or strata.
egen long survey_psu=group(year strat_id psu_id)


* retain only the top for-hire species in the for-hire choice set 
gen tab=1 if choice==1 & observed=="fh" & (!inlist(species_name, "stripedbass","haddock","atlanticcod","bluefintuna","atlanticmackerel") &  ///
																!inlist(species_name,"bluefish","winterflounder","blackseabass") & ///
																!inlist(species_name,"blueshark","tautog","shortfinmako", "redpolshakecusk"))
egen sumtab=sum(tab), by(group)
drop if sumtab==1
drop if mode1=="fh" & (!inlist(species_name,"stripedbass","haddock","atlanticcod","bluefintuna","atlanticmackerel") &  ///
																!inlist(species_name,"bluefish","winterflounder","blackseabass") & ///
																!inlist(species_name,"blueshark", "tautog","shortfinmako", "redpolshakecusk"))
drop tab sumtab


* retain only the top private boat species in the private boat choice set 
gen tab=1 if choice==1 & observed=="pr" & (!inlist(species_name,"stripedbass","atlanticmackerel","bluefintuna","haddock","bluefish") & ///
																	!inlist(species_name,"atlanticcod","winterflounder","tautog","blackseabass","summerflounder") & ///
																	!inlist(species_name,"redpolshakecusk","scup","littletunny_bonito","blueshark"))

egen sumtab=sum(tab), by(group)
drop if sumtab==1
drop if mode1=="pr" & (!inlist(species_name,"stripedbass","atlanticmackerel","bluefintuna","haddock","bluefish") &  ///
								!inlist(species_name,"atlanticcod","winterflounder","tautog","blackseabass","summerflounder") & ///
								!inlist(species_name,"redpolshakecusk","scup","littletunny_bonito","blueshark"))
drop tab sumtab


* restrict alternatives for observed for-hire trips to for-hire species, and observed private boat trip to private boat species
drop if observed=="pr" & mode1=="fh"
drop if observed=="fh" & mode1=="pr"


replace alt_name=species_name
drop alt
encode alt_name, gen(alt)

save "$output_dir\choice_data_master.dta", replace

/*
* random sub-sample for testing purposes

bysort group: gen tab=1 if _n==1
gen rand=runiform()
gen tab2=1 if tab==1 & rand>.5
egen sumtab2=sum(tab2), by(group)

drop if sumtab2==1
drop tab rand tab2 sumtab2
*/
/*
*-------------------------------------------------------------------------------
* Re-screen opening effects using the full sample
*-------------------------------------------------------------------------------
screen_open_hierarchy, minregs(2) mincases(50) minchoices(5) ///
    minyears(0) minpsus(0) minstrata(0) minoverlapcases(0)

local full_open_species_vars `r(speciesvars)'
local full_open_species_names `r(speciesnames)'
local full_open_month_vars `r(monthvars)'
local full_open_month_species `r(monthspecies)'
local full_open_month_numbers `r(monthnumbers)'
local full_open_anchor `r(reference)'
local full_open_pool `r(pooledspecies)'
local full_refmonth_species `r(refmonthspecies)'
local full_refmonths `r(refmonths)'

screen_species_cell_interactions, cell(state_id) prefix(ast) ///
    celltag(state) mincases(100) minchoices(10)
local full_altstate_vars `r(varlist)'
di "`full_altstate_vars"'"


screen_species_cell_interactions, cell(mode2) prefix(amd) ///
    celltag(mode) mincases(100) minchoices(10)
local full_altmode_vars `r(varlist)'
di "`full_altmode_vars"'"


screen_species_cell_interactions, cell(cal_month) prefix(am) ///
    celltag(mnth) mincases(50) minchoices(10)
local full_altmonth_vars `r(varlist)'
di "`full_altmonth_vars' "

local full_model_vars open_pool `full_open_species_vars' ///
    `full_open_month_vars' `full_altstate_vars' `full_altmonth_vars' ///
    catch_avail_14d predicted_cost100
	
local full_model_vars open_pool `full_open_species_vars' ///
    `full_open_month_vars'  `full_altmonth_vars' ///
    catch_avail_14d predicted_cost100
	

di "`full_open_species_vars'"
di "`full_open_month_vars'"
di "`full_altstate_vars'"
di "`full_altmonth_vars'"
*/


*drop species-month interactions occuring across only one or two psus
*drop am_littletunny_bonito_mnth6  am_bluefish_mnth5 am_scup_mnth8
*drop amd_tautog_mode1   
*drop  amd_bluefish_mode1   

u "$output_dir\choice_data_master.dta", clear 
* Species alternatives
preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name)
gen unchosen = available - chosen
gen byte supported = available>=50 & chosen>=5 & unchosen>=5

local full_supported_species
levelsof alt_name if supported, local(full_supported_species) clean
list alt_name available chosen unchosen if supported, noobs
restore

*2. Species-by-month effects
preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name month)
gen unchosen = available - chosen
gen byte supported =  chosen>=6 & unchosen>=6
list alt_name month available chosen unchosen , noobs

local am_species
local am_months
levelsof alt_name if supported, local(month_species) clean

foreach s of local month_species {
    quietly count if alt_name=="`s'" & supported
    local nmonths = r(N)

    if `nmonths'>=2 {
        local base_month
        local max_chosen = -1
        levelsof month if alt_name=="`s'" & supported, local(month_values)

        foreach m of local month_values {
            quietly summarize chosen if alt_name=="`s'" & month==`m' & supported, meanonly
            if r(mean)>`max_chosen' {
                local max_chosen = r(mean)
                local base_month = `m'
            }
        }

        di as text "`s': reference month `base_month'"

        foreach m of local month_values {
            if `m'!=`base_month' {
                local am_species `am_species' `s'
                local am_months `am_months' `m'
            }
        }
    }
    else {
        di as text "`s': fewer than two supported months; no month interaction"
    }
}
restore

local full_altmonth_vars
local nam : word count `am_species'
if `nam'>0 {
    forvalues i=1/`nam' {
        local s : word `i' of `am_species'
        local m : word `i' of `am_months'
        local v am_`s'_mnth`m'

        capture drop `v'
        gen byte `v' = (alt_name=="`s'" & month==`m')
        local full_altmonth_vars `full_altmonth_vars' `v'
    }
}




*3. Species-by-open effects
preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name open)
gen unchosen = available - chosen
gen byte supported = /*available>=50 &*/ chosen>=6 & unchosen>=6
bysort alt_name: egen supported_statuses = total(supported)
list alt_name open available chosen unchosen if supported, noobs

local full_open_species
levelsof alt_name if supported_statuses==2, local(full_open_species) clean
list alt_name open available chosen unchosen if supported_statuses==2, sepby(alt_name)
restore

capture drop open_pool
gen byte open_pool = open

local full_open_species_vars
foreach s of local full_open_species {
    local v osp_`s'
    capture drop `v'
    gen byte `v' = (alt_name=="`s'" & open==1)
    replace open_pool = 0 if alt_name=="`s'"
    local full_open_species_vars `full_open_species_vars' `v'
}

*4. Species-by-open-by-month effects
preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name month open)
gen unchosen = available - chosen
gen byte supported = /*available>=50 &*/ chosen>=5 & unchosen>=5
bysort alt_name month: egen supported_statuses = total(supported)
list alt_name month open available chosen unchosen if supported, noobs

keep if supported_statuses==2
bysort alt_name month: egen min_chosen = min(chosen)
bysort alt_name month: gen byte month_tag = (_n==1)

local om_species
local om_months
levelsof alt_name if month_tag, local(openmonth_species) clean

foreach s of local openmonth_species {
    quietly count if alt_name=="`s'" & month_tag
    local nmonths = r(N)

    if `nmonths'>=2 {
        local base_month
        local max_balanced = -1
        levelsof month if alt_name=="`s'" & month_tag, local(month_values)

        foreach m of local month_values {
            quietly summarize min_chosen if alt_name=="`s'" & month==`m' & month_tag, meanonly
            if r(mean)>`max_balanced' {
                local max_balanced = r(mean)
                local base_month = `m'
            }
        }

        di as text "`s': reference open-effect month `base_month'"

        foreach m of local month_values {
            if `m'!=`base_month' {
                local om_species `om_species' `s'
                local om_months `om_months' `m'
            }
        }
    }
    else {
        di as text "`s': fewer than two supported open/closed months; no monthly deviation"
    }
}
restore

local full_open_month_vars
local nom : word count `om_species'
if `nom'>0 {
    forvalues i=1/`nom' {
        local s : word `i' of `om_species'
        local m : word `i' of `om_months'
        local v omdev_`s'_m`m'

        capture drop `v'
        gen byte `v' = (alt_name=="`s'" & month==`m' & open==1)
        local full_open_month_vars `full_open_month_vars' `v'
    }
}

di as result "Species alternatives: `full_supported_species'"
di as result "Species-month variables: `full_altmonth_vars'"
di as result "Species-open variables: `full_open_species_vars'"
di as result "Species-open-month variables: `full_open_month_vars'"

asclogit choice catch_avail_14d predicted_cost100 open_pool `full_open_species_vars' `full_open_month_vars' `full_altmonth_vars' [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster survey_psu) 	
	
	
estimates store spec1_noavail
	
	spec1_noavail
	spec1_avail20
	spec1_avail30
	spec1_avail50
	
esttab spec1_noavail spec1_avail20 spec1_avail30 spec1_avail50  using "$output_dir\fishery_choice_results_labeled.rtf", ///
    replace rtf label b(3) se(3) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
stats(N N_case ll, fmt(0 0 3 ) ///
    labels("Alternative rows" "Choice cases" ///
           "Log likelihood" "McFadden pseudo-R2"))
asclogit choice catch_avail_14d predicted_cost100 open_pool `full_open_species_vars' `full_altmonth_vars' `full_open_month_vars' [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster survey_psu) 	
	
	
asclogit choice catch_avail_14d predicted_cost100 open_pool am_atlanticcod_mnth4-omdev_stripedbass_m5 [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster survey_psu) 	
	
	
	
gen byte sample4 = e(sample)
scalar ll_full4 = e(ll)
estimates store spec4


*file open screener using "$output_dir\supported_interaction_vars.txt", write replace
file write screener "Species alternatives: `full_supported_species'" _n
file write screener "Species-month variables: `full_altmonth_vars'" _n
file write screener "Species-open variables: `full_open_species_vars'" _n
file write screener "Species-open-month variables: `full_open_month_vars'" _n
file close screener



*/

*-------------------------------------------------------------------------------
* Estimate and save the full-sample model
*-------------------------------------------------------------------------------

*model1
estimates clear 

asclogit choice catch_avail_14d predicted_cost100 [pweight=wp_int] , ///
    case(group) alternatives(alt) vce(cluster survey_psu) 
gen byte sample1 = e(sample)
scalar ll_full1 = e(ll)
estimates store spec1

preserve
    keep if sample1
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_int * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null1 = r(sum)
restore

estimates restore spec1
estadd scalar mcfadden = 1 - scalar(ll_full1)/scalar(ll_null1)
estimates store spec1

drop sample1
	
	
*model 2
asclogit choice catch_avail_14d predicted_cost100  open_pool  osp_*  [pweight=wp_int],  ///
    case(group) alternatives(alt) vce(cluster survey_psu) 
gen byte sample2 = e(sample)
scalar ll_full2 = e(ll)
estimates store spec2

preserve
    keep if sample2
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_int * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null2 = r(sum)
restore

estimates restore spec2
estadd scalar mcfadden = 1 - scalar(ll_full2)/scalar(ll_null2)
estimates store spec2

drop sample2	
	
	
	
*model 3
asclogit choice catch_avail_14d predicted_cost100  open_pool  osp_* omdev_*  [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster survey_psu) 	
gen byte sample3 = e(sample)
scalar ll_full3 = e(ll)
estimates store spec3

preserve
    keep if sample3
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_int * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null3 = r(sum)
restore

estimates restore spec3
estadd scalar mcfadden = 1 - scalar(ll_full3)/scalar(ll_null3)
estimates store spec3

drop sample3




*model 4
asclogit choice catch_avail_14d predicted_cost100 open_pool  osp_* omdev_* am_atlanticcod* am_haddock*  [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster survey_psu) 	
gen byte sample4 = e(sample)
scalar ll_full4 = e(ll)
estimates store spec4

preserve
    keep if sample4
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_int * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null4 = r(sum)
restore

estimates restore spec4
estadd scalar mcfadden = 1 - scalar(ll_full4)/scalar(ll_null4)
estimates store spec4

drop sample4


*model 5	
asclogit choice catch_avail_14d predicted_cost100 open_pool  osp_* omdev_* am_*  [pweight=wp_int], ///
case(group) alternatives(alt) vce(cluster survey_psu) 	
gen byte sample5 = e(sample)
scalar ll_full5 = e(ll)
estimates store spec5

preserve
    keep if sample5
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_int * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null5 = r(sum)
restore

estimates restore spec5
estadd scalar mcfadden = 1 - scalar(ll_full5)/scalar(ll_null5)
estimates store spec5

drop sample5


*model 6
asclogit choice catch_avail_14d predicted_cost100 open_pool  osp_* omdev_* am_*  ast_* [pweight=wp_int] , ///
case(group) alternatives(alt) vce(cluster survey_psu) 	
gen byte sample6 = e(sample)
scalar ll_full6 = e(ll)
estimates store spec6

preserve
    keep if sample6
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_int * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null6 = r(sum)
restore

estimates restore spec6
estadd scalar mcfadden = 1 - scalar(ll_full6)/scalar(ll_null6)
estimates store spec6

drop sample6


*model 7
asclogit choice catch_avail_14d predicted_cost100 open_pool  osp_* omdev_* am_*  ast_* amd_* [pweight=wp_int] , ///
case(group) alternatives(alt) vce(cluster survey_psu) 
gen byte sample7 = e(sample)
scalar ll_full7 = e(ll)
estimates store spec7

preserve
    keep if sample7
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_int * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null7 = r(sum)
restore

estimates restore spec7
estadd scalar mcfadden = 1 - scalar(ll_full7)/scalar(ll_null7)
estimates store spec7

drop sample7


esttab spec1 spec2 spec3 spec4 spec5 spec6 spec7 /*spec8*/ using "$output_dir\fishery_choice_results_labeled.rtf", ///
    replace rtf label b(3) se(3) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    mtitles("Availability and cost" ///
			 "Opening effects" ///
			 "Monthly opening deviations" ///
			 "Monthly by cod/haddock" ///
			 "Monthly  all species" ///
			 "State + no mode effects" ///
			  "State +  mode effects") ///
stats(N N_case ll mcfadden, fmt(0 0 3 3) ///
    labels("Alternative rows" "Choice cases" ///
           "Log likelihood" "McFadden pseudo-R2"))
		   
		   
		   
esttab spec1 spec2 spec3 spec4 spec5 spec6 spec7 ///
    using "$output_dir\fishery_choice_results_labeled.rtf", ///
    replace rtf label b(3) se(3) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    mtitles("Availability and cost" ///
            "Opening effects" ///
            "Monthly opening deviations" ///
            "Monthly by cod/haddock" ///
            "Monthly all species" ///
            "State + no mode effects" ///
            "State + mode effects") ///
    stats(N N_case ll r2_p, fmt(0 0 3 3) ///
        labels("Alternative rows" "Choice cases" ///
               "Log likelihood" "McFadden pseudo-R2")) ///
    compress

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
			 
			 