
*===============================================================================
* FULL-SAMPLE MNL: SPECIES-SPECIFIC CATCH PREFERENCES AND WTP
* Sample: 2010–2025
*===============================================================================


version 19
clear all
set more off

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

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
* 1. LOAD FULL SAMPLE
*===============================================================================

use "$output_dir\choice_data_master15.dta", clear
keep if inrange(year, 2010, 2025)

assert !missing(choice, group, alt, alt_name, predicted_cost100, sqrt_catch_avail_14d)
bysort group: assert _N==15

* Verify exactly one chosen alternative per choice occasion
bysort group: egen byte n_choice=total(choice)
assert n_choice==1
drop n_choice

*===============================================================================
* 2. SPECIES x MONTH HARVEST OPENING EFFECTS
*===============================================================================

screen_species_month_open, species(alt_name) month(cal_month) open(open) ///
    minregs(2) mincases(50) minchoices(3)

local open_species_month_vars `r(varlist)'

local cod_open_months
local hadd_open_months

foreach s in atlanticcod haddock {
    forvalues mm=1/12 {
        local v open_`s'_mnth`mm'
        local included : list v in open_species_month_vars
        if `included' {
            if "`s'"=="atlanticcod" local cod_open_months `cod_open_months' `mm'
            if "`s'"=="haddock" local hadd_open_months `hadd_open_months' `mm'
        }
    }
}

*===============================================================================
* 3. ALTERNATIVE x STATE, MODE, AND MONTH EFFECTS
*===============================================================================

screen_alt_interactions, cell(state_id) prefix(ast) celltag(state) ///
    mincases(100) minchoices(10)

local altstate_vars `r(varlist)'

screen_alt_interactions, cell(mode_id) prefix(ad) celltag(mode) ///
    mincases(100) minchoices(10)

local altmode_vars `r(varlist)'

screen_alt_interactions, cell(cal_month) prefix(am) celltag(mnth) ///
    mincases(50) minchoices(5)

local altmonth_vars `r(varlist)'

*===============================================================================
* 4. GENERATE SPECIES-SPECIFIC CATCH VARIABLES
*===============================================================================

* Cod and haddock interactions
gen double catch_cod=catch_avail_14d*(alt_name=="atlanticcod")
gen double catch_haddock=catch_avail_14d*(alt_name=="haddock")

/*
gen double harvest_cod=sqrt_harvest_avail_14d*(alt_name=="atlanticcod")
gen double harvest_haddock=sqrt_harvest_avail_14d*(alt_name=="haddock")

gen double release_cod=sqrt_release_avail_14d*(alt_name=="atlanticcod")
gen double release_haddock=sqrt_release_avail_14d*(alt_name=="haddock")
*/

* Separate interactions for all 15 species
local catch_species_vars
local harvest_species_vars
local release_species_vars

levelsof alt_name, local(species_list)

foreach s of local species_list {
    gen double catch_`s'_full=catch_avail_14d*(alt_name=="`s'")
    local catch_species_vars `catch_species_vars' catch_`s'_full
	/*
	gen double harvest_`s'_full=sqrt_harvest_avail_14d*(alt_name=="`s'")
    local harvest_species_vars `harvest_species_vars' harvest_`s'_full
	
	gen double release_`s'_full=sqrt_release_avail_14d*(alt_name=="`s'")
    local release_species_vars `releaset_species_vars' release_`s'_full
	*/
}


*pooled open variable for cod/haddock and other species 
gen byte open_cod_pool = 0
foreach mm of local cod_open_months {
    replace open_cod_pool = open if alt_name=="atlanticcod" & cal_month==`mm'
}

gen byte open_hadd_pool = 0
foreach mm of local hadd_open_months {
    replace open_hadd_pool = open if alt_name=="haddock" & cal_month==`mm'
}

levelsof alt_name if !inlist(alt_name,"atlanticcod", "haddock"), local(species_list2)


foreach s of local species_list2 {
}


* Keep the existing month-specific opening effects for other species.
local other_open_vars
foreach v of local open_species_month_vars {
    if strpos("`v'", "open_atlanticcod_")!=1 & strpos("`v'", "open_haddock_")!=1 {
        local other_open_vars `other_open_vars' `v'
    }
}


*===============================================================================
* 5. DEFINE MODEL SPECIFICATIONS
*===============================================================================

local controls `open_species_month_vars' `altstate_vars' `altmode_vars' `altmonth_vars'

* Model 1: Common catch coefficient
local model1_vars `controls' catch_avail_14d predicted_cost100

* Model 2: Cod/haddock-specific deviations from common catch coefficient
local model2_vars `controls' catch_avail_14d catch_cod catch_haddock predicted_cost100

* Model 3: Fully species-specific catch coefficients
local model3_vars `controls' `catch_species_vars' predicted_cost100


*===============================================================================
* 6. ESTIMATE MODELS
*===============================================================================
asclogit choice `other_open_vars' open_cod_pool open_hadd_pool ///
    `altstate_vars' `altmode_vars' `altmonth_vars' ///
    catch_avail_14d predicted_cost100 [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster psu_id)

estimates save "$output_dir\model1_pooledopen.ster", replace


asclogit choice `other_open_vars' open_cod_pool open_hadd_pool ///
    `altstate_vars' `altmode_vars' `altmonth_vars' ///
    catch_avail_14d catch_cod catch_haddock predicted_cost100 [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster psu_id)

estimates save "$output_dir\model2_pooledopen.ster", replace



forvalues m=1/2 {

    di as text _newline "=================================================="
    di as text "Estimating full-sample model `m'"
    di as text "=================================================="

    asclogit choice `model`m'_vars' [pweight=wp_int], ///
        case(group) alternatives(alt) vce(cluster psu_id)

    estimates store model`m'

    estimates save "$output_dir\mnl_fullsample_catch_model`m'.ster", replace
}


*estimates table /*model1*/ model2 model3, stats(N ll aic bic)



* Estimates of WTP for regulations

*Model 1 pooled open
estimates use "$output_dir\model1_pooledopen.ster"

nlcom ///
    (wtp_cod_open: -100*_b[open_cod_pool]/_b[predicted_cost100]) ///
    (wtp_hadd_open: -100*_b[open_hadd_pool]/_b[predicted_cost100])
	
*Model 2 pooled open
estimates use "$output_dir\model2_pooledopen.ster"

nlcom ///
    (wtp_cod_open: -100*_b[open_cod_pool]/_b[predicted_cost100]) ///
    (wtp_hadd_open: -100*_b[open_hadd_pool]/_b[predicted_cost100])
	
* Model 1/2 trip weighted open effect
qui{
use "$output_dir\choice_data_master15.dta", clear
keep if inrange(year, 2010, 2025)

assert !missing(choice, group, alt, alt_name, predicted_cost100, sqrt_catch_avail_14d)
bysort group: assert _N==15

* Verify exactly one chosen alternative per choice occasion
bysort group: egen byte n_choice=total(choice)
assert n_choice==1
drop n_choice

screen_species_month_open, species(alt_name) month(cal_month) open(open) ///
    minregs(2) mincases(50) minchoices(3)
global open_species_month_vars `r(varlist)'

local open_vars $open_species_month_vars
local cod_open_months
local hadd_open_months

foreach s in atlanticcod haddock {
    forvalues mm=1/12 {
        local v open_`s'_mnth`mm'
        local included : list v in open_vars

        if `included' {
            if "`s'"=="atlanticcod" local cod_open_months `cod_open_months' `mm'
            if "`s'"=="haddock" local hadd_open_months `hadd_open_months' `mm'
        }
    }
}

di as text "Supported cod months: `cod_open_months'"
di as text "Supported haddock months: `hadd_open_months'"
}
* Load coefficients after preparing the data and supported month lists.
estimates use "$output_dir\mnl_fullsample_catch_model1.ster"

* Verify positive, nonmissing survey weights.
*drop if wp_int==0
*assert wp_int>0 & !missing(wp_int)

foreach s in atlanticcod haddock {
    if "`s'"=="atlanticcod" local months `cod_open_months'
    if "`s'"=="haddock" local months `hadd_open_months'

    if "`months'"=="" {
        di as error "No supported opening months for `s'"
        continue
    }

    local numerator
    local denominator 0

    foreach mm of local months {
        * One species row per choice occasion; include all targeting choices.
		quietly summarize wp_int if alt_name=="`s'" & cal_month==`mm' & wp_int>0 & !missing(wp_int), meanonly
        if r(N)==0 {
            di as error "No observations for `s' in month `mm'"
            exit 2000
        }

        local month_weight = r(sum)
        local denominator = `denominator' + `month_weight'

        di as text "`s', month `mm': sum of trip weights = " %15.2fc `month_weight'

        if "`numerator'"=="" local numerator "`month_weight'*_b[open_`s'_mnth`mm']"
        else local numerator "`numerator' + `month_weight'*_b[open_`s'_mnth`mm']"
    }

    if `denominator'<=0 {
        di as error "Total weight is zero for `s'"
        exit 498
    }

    di as text "`s': trip-weighted opening WTP across supported months"
    nlcom (wtp_open: -100*((`numerator')/`denominator')/_b[predicted_cost100])
}


estimates use "$output_dir\mnl_fullsample_catch_model2.ster"

* Verify positive, nonmissing survey weights.
*drop if wp_int==0
*assert wp_int>0 & !missing(wp_int)

foreach s in atlanticcod haddock {
    if "`s'"=="atlanticcod" local months `cod_open_months'
    if "`s'"=="haddock" local months `hadd_open_months'

    if "`months'"=="" {
        di as error "No supported opening months for `s'"
        continue
    }

    local numerator
    local denominator 0

    foreach mm of local months {
        * One species row per choice occasion; include all targeting choices.
		quietly summarize wp_int if alt_name=="`s'" & cal_month==`mm' & wp_int>0 & !missing(wp_int), meanonly
        if r(N)==0 {
            di as error "No observations for `s' in month `mm'"
            exit 2000
        }

        local month_weight = r(sum)
        local denominator = `denominator' + `month_weight'

        di as text "`s', month `mm': sum of trip weights = " %15.2fc `month_weight'

        if "`numerator'"=="" local numerator "`month_weight'*_b[open_`s'_mnth`mm']"
        else local numerator "`numerator' + `month_weight'*_b[open_`s'_mnth`mm']"
    }

    if `denominator'<=0 {
        di as error "Total weight is zero for `s'"
        exit 498
    }

    di as text "`s': trip-weighted opening WTP across supported months"
    nlcom (wtp_open: -100*((`numerator')/`denominator')/_b[predicted_cost100])
}

	
	
* DCE data 
u "$output_dir\DCE_regs_data.dta", clear 
*estimates use "$output_dir\DCE_regs.ster"
estimates use "$output_dir\DCE_regs_mxl.ster"

* Illustrative regulations within the survey design; select your comparison profile.
local cod_bag_ref 2
local cod_size_ref 20
local hadd_bag_ref 2
local hadd_size_ref 20

nlcom ///
    (wtp_cod_open: -(`cod_bag_ref'*_b[cod_bag_open] + `cod_size_ref'*_b[cod_size_open] - _b[cod_closed_x])/_b[cost]) ///
    (wtp_hadd_open: -(`hadd_bag_ref'*_b[hadd_bag_open] + `hadd_size_ref'*_b[hadd_size_open] - _b[hadd_closed_x])/_b[cost])
	
	

gen double cod_bag_dev = cond(cod_open==1, cod_bag-`cod_bag_ref', 0)
gen double cod_size_dev = cond(cod_open==1, cod_min_size-`cod_size_ref', 0)
gen double hadd_bag_dev = cond(hadd_open==1, hadd_bag-`hadd_bag_ref', 0)
gen double hadd_size_dev = cond(hadd_open==1, hadd_min_size-`hadd_size_ref', 0)

*clogit choice cod_open hadd_open cod_bag_dev cod_size_dev hadd_bag_dev hadd_size_dev cost asc_optout, group(gid) vce(cluster qtid)
mixlogit  choice   cod_bag_dev cod_size_dev hadd_bag_dev hadd_size_dev cost asc_optout,  group(gid) id(qtid) ///
    rand(cod_open hadd_open)
estimates save "$output_dir\DCE_regs_mxl2.ster", replace


nlcom ///
    (wtp_cod_open: -_b[cod_open]/_b[cost]) ///
    (wtp_hadd_open: -_b[hadd_open]/_b[cost])
	
	





*===============================================================================
* COMBINE CE AND FISHERY CHOICE WTP ESTIMATES
*===============================================================================
version 19
clear all
set more off

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

tempfile wtp_results
tempname postwtp

postfile `postwtp' str20 model str10 species ///
    byte catch_from catch_to ///
    double wtp se lb ub using `wtp_results', replace

*-------------------------------------------------------------------------------
* A. STATED PREFERENCE
*-------------------------------------------------------------------------------
/*
set seed 03211990
global misc_data_cd "E:\Lou_projects\groundfishRDM\2027_mgt_cycle/miscellaneous"
u "$misc_data_cd\CE_survey_data.dta", clear 

gen sqrt_cod_catch=sqrt(codkpt+codrel)
gen sqrt_hadd_catch=sqrt(hadkpt+hadrel)
gen cod_catch=codkpt+codrel
gen hadd_catch=hadkpt+hadrel

global max_options ///
    difficult intmethod(halton) intpoints(500) ///
    technique(bhhh 15 nr 5) iterate(25) ///
    nrtolerance(1e-3)
	
cmset qtid scenario alt
eststo m0_catch_gf: cmxtmixlogit choice cost /// 
					 nofish_age nofish_male ///
					 nofish_total_days12 ///
					 nofish_likely_to_fish ///
					 nofish_fish_pref_more ///
					 nofish_inc_med nofish_inc_high ///
					nofish_educ_coll ///
					nofish_educ_grad ///
					nofish_own_boat if no_choice!=1, ///
					random(cod_catch hadd_catch nofish) noconstant $max_options
					
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"				
estimates save "$output_dir\m0_catch_gf.ster", replace
	
*estimates restore m0_catch_gf
*/

estimates use "$output_dir\m0_catch_gf.ster"

foreach s in cod hadd {

    local catch_var `s'_catch

    forvalues q0=0/3 {
        local q1=`q0'+1
        local delta=`q1'-`q0'

        quietly nlcom (wtp: ///
            -_b[`catch_var']/_b[cost]*`delta')

        matrix B=r(b)
        matrix V=r(V)

        local wtp=B[1,1]
        local se=sqrt(V[1,1])
        local lb=`wtp'-1.96*`se'
        local ub=`wtp'+1.96*`se'

        post `postwtp' ("SP") ("`s'") ///
            (`q0') (`q1') (`wtp') (`se') (`lb') (`ub')
    }
}

*-------------------------------------------------------------------------------
* B. REVEALED PREFERENCE
*-------------------------------------------------------------------------------

estimates use "$output_dir\mnl_fullsample_catch_model2.ster"

foreach s in cod haddock {

    forvalues q0=0/3 {
        local q1=`q0'+1
        local delta=`q1'-`q0'

        quietly nlcom (wtp: ///
            -100*(_b[catch_avail_14d]+_b[catch_`s']) ///
            /_b[predicted_cost100]*`delta')

        matrix B=r(b)
        matrix V=r(V)

        local wtp=B[1,1]
        local se=sqrt(V[1,1])
        local lb=`wtp'-1.96*`se'
        local ub=`wtp'+1.96*`se'

        local species=cond("`s'"=="haddock","hadd","cod")

        post `postwtp' ("RP M2") ("`species'") ///
            (`q0') (`q1') (`wtp') (`se') (`lb') (`ub')
    }
}


estimates use "$output_dir\mnl_fullsample_catch_model3.ster"

foreach s in atlanticcod haddock {

    local species=cond("`s'"=="atlanticcod","Cod","Haddock")

    forvalues q0=0/3 {
        local q1=`q0'+1
        local delta=`q1'-`q0'

        quietly nlcom (wtp: ///
            -100*_b[catch_`s'_full]/_b[predicted_cost100]*`delta')

        matrix B=r(b)
        matrix V=r(V)

        local wtp=B[1,1]
        local se=sqrt(V[1,1])
        local lb=`wtp'-1.96*`se'
        local ub=`wtp'+1.96*`se'

        post `postwtp' ("RP M3") ("`species'") ///
            (`q0') (`q1') (`wtp') (`se') (`lb') (`ub')
    }
}

postclose `postwtp'
use `wtp_results', clear



replace species="Haddock" if species=="hadd"
replace species="Cod" if species=="cod"
format wtp se lb ub %9.2f
sort species catch_from model

list, sepby(species catch_from) noobs





***