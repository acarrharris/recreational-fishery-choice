

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"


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





u "$output_dir\choice_data_master.dta", clear 

preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name state open)
gen unchosen = available - chosen
gen byte supported = chosen>=6 & unchosen>=6
bysort alt_name state: egen supported_statuses = total(supported)
list alt_name state open available chosen unchosen if supported_statuses==2, sepby(alt_name state)
list alt_name state open available chosen unchosen , sepby(alt_name state)
restore

*1. Species-by-month effects
preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name month)
gen unchosen = available - chosen
gen byte supported =  chosen>=6 & unchosen>=6
list alt_name month available chosen unchosen , noobs

local am_species
local am_months
local am_reference_months
local month_values

levelsof alt_name if supported, local(month_species) clean

foreach s of local month_species {
    quietly count if alt_name=="`s'" & supported
    local nmonths = r(N)

	levelsof month if alt_name=="`s'", local(all_months)
	levelsof month if alt_name=="`s'" & supported, local(supported_months)
	local unsupported_months : list all_months - supported_months


	levelsof month if alt_name=="`s'" & supported, local(month_values)

	if `nmonths'>=2 {
	local base_month : word 1 of `month_values'
		di as text "`s': supported months = `supported_months'; reference = `base_month'; unsupported months pooled with baseline = `unsupported_months'"

		foreach m of local month_values {
			if `m'!=`base_month' {
				local am_species `am_species' `s'
				local am_months `am_months' `m'
				local am_reference_months `am_reference_months' `base_month'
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
        local b : word `i' of `am_reference_months'
        local v am_`s'_mnth`m'

        capture drop `v'
        gen byte `v' = (alt_name=="`s'" & month==`m')
        label variable `v' "`s' x month `m' (reference month `b')"
        local full_altmonth_vars `full_altmonth_vars' `v'
    }
}




*2. Species-by-open effects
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

capture drop open_common
gen byte open_common = open
label variable open_common "Open"

local full_open_deviation_vars
foreach s of local full_open_species {
    local v odev_`s'
    capture drop `v'
    gen byte `v' = (alt_name=="`s'" & open==1)
    label variable `v' "`s' x open"
    local full_open_deviation_vars `full_open_deviation_vars' `v'
}


*3. Species-by-open-by-month effects
preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name month open)
gen unchosen = available - chosen
gen byte supported = /*available>=50 &*/ chosen>=5 & unchosen>=5
bysort alt_name month: egen supported_statuses = total(supported)
list alt_name month open available chosen unchosen if supported, noobs

gen byte eligible_open_month = (supported_statuses==2)

levelsof alt_name, local(all_openmonth_species) clean
foreach s of local all_openmonth_species {
    levelsof month if alt_name=="`s'", local(all_months)
    levelsof month if alt_name=="`s'" & eligible_open_month, local(eligible_months)
    local unsupported_months : list all_months - eligible_months

    di as text "`s': eligible open/closed months = `eligible_months'; unsupported months pooled with baseline = `unsupported_months'"
}

keep if eligible_open_month
keep if supported_statuses==2
bysort alt_name month: egen min_chosen = min(chosen)
bysort alt_name month: gen byte month_tag = (_n==1)

local om_species
local om_months
local om_reference_months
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
				local om_reference_months `om_reference_months' `base_month'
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
        local b : word `i' of `om_reference_months'
        local v omdev_`s'_m`m'

        capture drop `v'
        gen byte `v' = (alt_name=="`s'" & month==`m' & open==1)
        label variable `v' "`s' x open x month `m' (reference month `b')"
        local full_open_month_vars `full_open_month_vars' `v'
    }
}




*4. Species-by-state effects
encode state, gen(state_screen)
encode mode1, gen(mode_screen)
*tab state state_screen
*tab mode1 mode_screen

preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name state_screen)
gen unchosen = available - chosen
gen byte supported = chosen>=10 & unchosen>=10
bysort alt_name: egen supported_states = total(supported)
list alt_name state_screen available chosen unchosen if supported, sepby(alt_name)

local state_vlabel : value label state_screen
levelsof alt_name, local(all_species) clean

foreach s of local all_species {
    levelsof state_screen if alt_name=="`s'", local(all_state_codes)
    levelsof state_screen if alt_name=="`s'" & supported, local(supported_state_codes)
    local unsupported_state_codes : list all_state_codes - supported_state_codes

    local supported_states
    foreach c of local supported_state_codes {
        local state_name : label (`state_vlabel') `c'
        local supported_states "`supported_states' `state_name'"
    }

    local unsupported_states
    foreach c of local unsupported_state_codes {
        local state_name : label (`state_vlabel') `c'
        local unsupported_states "`unsupported_states' `state_name'"
    }

    di as text "`s': supported states =`supported_states'; unsupported states pooled with baseline =`unsupported_states'"
}


local ast_species
local ast_cells
local ast_reference_cells
levelsof alt_name if supported, local(state_species) clean

foreach s of local state_species {
    quietly count if alt_name=="`s'" & supported
    local nstates = r(N)

    if `nstates'>=2 {
        local base_state
        local max_chosen = -1
        levelsof state_screen if alt_name=="`s'" & supported, local(state_values)

        foreach c of local state_values {
            quietly summarize chosen if alt_name=="`s'" & state_screen==`c' & supported, meanonly
            if r(mean)>`max_chosen' {
                local max_chosen = r(mean)
                local base_state = `c'
            }
        }

        local state_vlabel : value label state_screen
        local base_label : label (`state_vlabel') `base_state'
        di as text "`s': reference state = `base_label'"

        foreach c of local state_values {
            if `c'!=`base_state' {
                local ast_species `ast_species' `s'
                local ast_cells `ast_cells' `c'
                local ast_reference_cells `ast_reference_cells' `base_state'
            }
        }
    }
    else {
        di as text "`s': fewer than two supported states; no state interaction"
    }
}
restore

local full_altstate_vars
local nast : word count `ast_species'
if `nast'>0 {
    local state_vlabel : value label state_screen

    forvalues i=1/`nast' {
        local s : word `i' of `ast_species'
        local c : word `i' of `ast_cells'
        local b : word `i' of `ast_reference_cells'
        local cat_label : label (`state_vlabel') `c'
        local base_label : label (`state_vlabel') `b'
        local v ast_`s'_state`c'

        capture drop `v'
        gen byte `v' = (alt_name=="`s'" & state_screen==`c')
        label variable `v' "`s' x state `cat_label' (reference state `base_label')"
        local full_altstate_vars `full_altstate_vars' `v'
    }
}


* Species by mode effects
preserve
collapse (count) available=choice (sum) chosen=choice, by(alt_name mode_screen)
gen unchosen = available - chosen
gen byte supported = chosen>=25 & unchosen>=25
bysort alt_name: egen supported_modes = total(supported)
list alt_name mode_screen available chosen unchosen if supported, sepby(alt_name)

local mode_vlabel : value label mode_screen
levelsof alt_name, local(all_species) clean

foreach s of local all_species {
    levelsof mode_screen if alt_name=="`s'", local(all_mode_codes)
    levelsof mode_screen if alt_name=="`s'" & supported, local(supported_mode_codes)
    local unsupported_mode_codes : list all_mode_codes - supported_mode_codes

    local supported_modes
    foreach c of local supported_mode_codes {
        local mode_name : label (`mode_vlabel') `c'
        local supported_modes "`supported_modes' `mode_name'"
    }

    local unsupported_modes
    foreach c of local unsupported_mode_codes {
        local mode_name : label (`mode_vlabel') `c'
        local unsupported_modes "`unsupported_modes' `mode_name'"
    }

    di as text "`s': supported modes =`supported_modes'; unsupported modes pooled with baseline =`unsupported_modes'"
}


local amd_species
local amd_cells
local amd_reference_cells
levelsof alt_name if supported, local(mode_species) clean

foreach s of local mode_species {
    quietly count if alt_name=="`s'" & supported
    local nmodes = r(N)

    if `nmodes'>=2 {
        local base_mode
        local max_chosen = -1
        levelsof mode_screen if alt_name=="`s'" & supported, local(mode_values)

        foreach c of local mode_values {
            quietly summarize chosen if alt_name=="`s'" & mode_screen==`c' & supported, meanonly
            if r(mean)>`max_chosen' {
                local max_chosen = r(mean)
                local base_mode = `c'
            }
        }

        local mode_vlabel : value label mode_screen
        local base_label : label (`mode_vlabel') `base_mode'
        di as text "`s': reference mode = `base_label'"

        foreach c of local mode_values {
            if `c'!=`base_mode' {
                local amd_species `amd_species' `s'
                local amd_cells `amd_cells' `c'
                local amd_reference_cells `amd_reference_cells' `base_mode'
            }
        }
    }
    else {
        di as text "`s': fewer than two supported modes; no mode interaction"
    }
}
restore

local full_altmode_vars
local namd : word count `amd_species'
if `namd'>0 {
    local mode_vlabel : value label mode_screen

    forvalues i=1/`namd' {
        local s : word `i' of `amd_species'
        local c : word `i' of `amd_cells'
        local b : word `i' of `amd_reference_cells'
        local cat_label : label (`mode_vlabel') `c'
        local base_label : label (`mode_vlabel') `b'
        local v amd_`s'_mode`c'

        capture drop `v'
        gen byte `v' = (alt_name=="`s'" & mode_screen==`c')
        label variable `v' "`s' x mode `cat_label' (reference mode `base_label')"
        local full_altmode_vars `full_altmode_vars' `v'
    }
}




label variable catch_avail_14d "Mean catch-per-trip, previous 14 days "
label variable predicted_cost100 "Predicted trip cost ($ hundreds)"


di as result "Species-month variables: `full_altmonth_vars'"
di as result "Species-open variables: `full_open_deviation_vars'"
di as result "Species-open-month variables: `full_open_month_vars'"
di as result "Species-state variables: `full_altstate_vars'"
di as result "Species-mode variables: `full_altmode_vars'"



/*
asclogit choice catch_avail_14d predicted_cost100 open_common `full_open_deviation_vars' `full_open_month_vars' `full_altstate_vars' [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster survey_psu) 	
	
	
asclogit choice catch_avail_14d predicted_cost100 open_pool `full_open_species_vars' `full_open_month_vars' `full_altmonth_vars'  `full_altstate_vars' [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster survey_psu) 	
	
	
asclogit choice catch_avail_14d predicted_cost100 open_pool `full_open_species_vars' `full_open_month_vars' `full_altmonth_vars' [pweight=wp_int], ///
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
*/


*/

*-------------------------------------------------------------------------------
* Estimate and save the full-sample model
*-------------------------------------------------------------------------------

drop if wp_int==0	
summarize wp_int if choice==1, meanonly
local meanw = r(mean)
gen double wp_scaled = wp_int / `meanw'



	
*model1
/*
estimates clear 

asclogit choice catch_avail_14d predicted_cost100  [pweight=wp_scaled], ///
    case(group) alternatives(alt) vce(cluster survey_psu)  difficult iterate(500)
gen byte sample1 = e(sample)
scalar ll_full1 = e(ll)
estimates store spec1

preserve
    keep if sample1
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_scaled * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null1 = r(sum)
restore

estimates restore spec1
estadd scalar mcfadden = 1 - scalar(ll_full1)/scalar(ll_null1)
estimates store spec1

drop sample1

*model 2
asclogit choice catch_avail_14d predicted_cost100 open_common [pweight=wp_scaled], ///
    case(group) alternatives(alt) vce(cluster survey_psu)  difficult iterate(500)
gen byte sample2 = e(sample)
scalar ll_full2 = e(ll)
estimates store spec2

preserve
    keep if sample2
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_scaled * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null2 = r(sum)
restore

estimates restore spec2
estadd scalar mcfadden = 1 - scalar(ll_full2)/scalar(ll_null2)
estimates store spec2

drop sample2	

		
*model 3
asclogit choice catch_avail_14d predicted_cost100 open_common `full_open_deviation_vars' [pweight=wp_scaled], ///
    case(group) alternatives(alt) vce(cluster survey_psu)  difficult iterate(500)
gen byte sample3 = e(sample)
scalar ll_full3 = e(ll)
estimates store spec3

preserve
    keep if sample3
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_scaled * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null3 = r(sum)
restore

estimates restore spec3
estadd scalar mcfadden = 1 - scalar(ll_full3)/scalar(ll_null3)
estimates store spec3

drop sample3
	
	
	
*model 4
asclogit choice catch_avail_14d predicted_cost100 open_common `full_open_deviation_vars'  `full_altmonth_vars'  [pweight=wp_scaled], ///
    case(group) alternatives(alt) vce(cluster survey_psu) difficult iterate(500)	 
gen byte sample4 = e(sample)
scalar ll_full4 = e(ll)
estimates store spec4

preserve
    keep if sample4
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_scaled * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null4 = r(sum)
restore

estimates restore spec4
estadd scalar mcfadden = 1 - scalar(ll_full4)/scalar(ll_null4)
estimates store spec4

drop sample4



*model 5
asclogit choice catch_avail_14d predicted_cost100 open_common `full_open_deviation_vars'  `full_altmonth_vars' `full_open_month_vars' [pweight=wp_scaled], ///
    case(group) alternatives(alt) vce(cluster survey_psu) 	difficult iterate(500)
gen byte sample5 = e(sample)
scalar ll_full5 = e(ll)
estimates store spec5

preserve
    keep if sample5
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_scaled * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null5 = r(sum)
restore

estimates restore spec5
estadd scalar mcfadden = 1 - scalar(ll_full5)/scalar(ll_null5)
estimates store spec5

drop sample5


*model 6	
asclogit choice catch_avail_14d predicted_cost100 open_common `full_open_deviation_vars'  `full_altmonth_vars' `full_open_month_vars' `full_altstate_vars' [pweight=wp_scaled], ///
case(group) alternatives(alt) vce(cluster survey_psu) 	difficult iterate(500)
gen byte sample6 = e(sample)
scalar ll_full6 = e(ll)
estimates store spec6

preserve
    keep if sample6
    bysort group: gen long nalt = _N
    bysort group: keep if _n == 1
    gen double ll0_case = wp_scaled * ln(1/nalt)
    quietly summarize ll0_case, meanonly
    scalar ll_null6 = r(sum)
restore

estimates restore spec6
estadd scalar mcfadden = 1 - scalar(ll_full6)/scalar(ll_null6)
estimates store spec6
drop sample6


esttab spec1  spec2 spec3 spec4 spec5 spec6  using "$output_dir\fishery_choice_results_labeled.rtf", ///
    replace rtf label b(3) se(3) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    mtitles("Availability and cost" ///
			 "Common opening effect" ///
			 "Species opening effects" ///
			 "Monthly effects" ///
			 "Monthly open effects by species " ///
			 "State effects") ///
stats(N N_case ll mcfadden, fmt(0 0 3 3) ///
    labels("Alternative rows" "Choice cases" ///
           "Log likelihood" "McFadden pseudo-R2"))
		   
*/


* Nested logit estimation
/*
nlogitgen species_group=alt( ///
    ground: atlanticcod | haddock | redpolshakecusk , ///
    benthic: summerflounder | winterflounder | tautog, ///
    seabass: blackseabass | scup, ///
    pelagic: stripedbass | bluefish | littletunny_bonito | atlanticmackerel, ///
    shark: blueshark, mako: shortfinmako, tuna: bluefintuna)
assert !missing(species_group)
*/
nlogitgen species_group=alt( ///
    ground: atlanticcod | haddock | redpolshakecusk , ///
    benthic: summerflounder | winterflounder | tautog, ///
    seabass: blackseabass , ///
	scup: scup, ///
    pelagic: stripedbass | bluefish | littletunny_bonito | atlanticmackerel, ///
    shark: blueshark, mako: shortfinmako, tuna: bluefintuna)
	
	
* Singleton nests have no separately identified dissimilarity parameter.
constraint define 901 [/species_group]shark_tau=1
constraint define 902 [/species_group]mako_tau=1
constraint define 903 [/species_group]tuna_tau=1

constraint 901 [tuna_tau]_cons = 1
constraint 902 [shark_tau]_cons = 1
constraint 903 [mako_tau]_cons = 1
constraint 904 [seabass_tau]_cons = 1
constraint 905 [scup_tau]_cons = 1


nlogittree alt species_group, choice(choice) case(group)

isid group alt
assert inlist(choice, 0, 1)
bysort group: egen byte n_chosen = total(choice)
assert n_chosen == 1
bysort group: assert wp_scaled == wp_scaled[1]


nlogit choice catch_avail_14d predicted_cost100 open_common ///
                || species_group: || alt:, case(group) vce(cluster survey_psu) ///
                difficult iterate(100)
		   
tab choice species_group
		   
		   
		   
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
			 
			 