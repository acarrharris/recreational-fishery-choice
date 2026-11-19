
qui{
global input_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

set seed 03211990

* Regulation alternatives
use "$input_dir/daily_rec_regulations_2010_2025.dta", clear
drop state_mode state_mode2
rename prim1_common alt_name

isid state mode date alt_name
bysort state mode date: assert _N==15

tempfile regs
save `regs', replace

* MRIP trips
use "$input_dir/trip_data.dta", clear
rename mode1 mode

gen byte in_sample=(inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
                    inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
                    inlist(prim1_common, "summerflounder", "tautog", "tuna", "winterflounder")) & ///
                   inlist(mode, "pr", "fh") & area_s=="WGOM"

keep if in_sample
*keep if year<=2024
* Remove this for final estimation
*sample 10000, count



* Expand each trip to the 15 regulation alternatives
joinby state mode date using `regs'


* Cost-model species coding
merge m:1 alt_name using "$output_dir\trip_cost_species_codes.dta", keep(master match)
assert _merge==3
drop _merge


* Choice occasion and alternative
egen group=group(psu_id strat_id id_code state mode date year)
encode alt_name, gen(alt)

bysort group: assert _N==15
gen byte choice=prim1_common==alt_name
bysort group: egen n_choice=total(choice)
assert n_choice==1
drop n_choice
save "$output_dir\choice_data_full15.dta", replace


* Check for good variation in species-specific open effects 
preserve
bysort alt_name state mode month year: keep if _n==1
bysort alt_name state mode month: egen min_open=min(open)
bysort alt_name state mode month: egen max_open=max(open)
bysort alt_name state mode month: gen n_years = _N
bysort alt_name state mode month: egen n_open_years=total(open==1)
bysort alt_name state mode month: egen n_closed_years=total(open==0)

gen byte varies_open=min_open==0 & max_open==1
gen byte strong_variation=n_open_years>=1 & n_closed_years>=1

bysort alt_name state mode month: keep if _n==1

keep alt_name state mode month n_years n_open_years n_closed_years varies_open strong_variation
sort alt_name state mode month

bysort alt_name: egen n_strong_species=total(strong_variation)
tab alt_name if n_strong_species>=2
levelsof alt_name if n_strong_species>=2, local(identified_species)
restore


*randomly select X total alternatives
gen rand =runiform()
bysort group choice (rand): gen n=_n
order group choice rand n
*keep if choice==1 | n<=6
*save "$output_dir\choice_data_sample7.dta", replace



* Match other cost-model inputs
destring wave, replace
destring area_x, replace

gen byte mode_cost=1 if mode=="fh"
replace mode_cost=2 if mode=="pr"
drop mode
rename mode_cost mode

assert !missing(primary_target, mode, area_x, wave)


* Predict trip cost
estimates use "$output_dir\trip_cost_model.ster"
predict double predicted_cost, mu
gen predicted_cost100=predicted_cost/100

* Availability (mean catch-per-trip past 14 days)
merge m:1 date alt_name mode using  "$output_dir\availability.dta", keep(1 3) nogen

* Final choice-set checks
count if missing(open)
count if missing(predicted_cost)

tab alt_name if missing(open)
tab alt_name if missing(predicted_cost)

preserve
keep if missing(open)

count
if `r(N)'>0{
contract state mode year alt_name
sort alt_name state mode year
list, sepby(alt_name state mode)
}
restore

assert !missing(open, predicted_cost) 
bysort group alt: assert _N==1

order strat_id psu_id psu_id id_code prim1_common group  alt choice primary_target mode
sort  strat_id psu_id psu_id id_code alt

/*
*remove alternatives for species-state-mode-year combinations for which there were no dtrips
preserve 
use "$input_dir/zero_dtrip_strata.dta", clear 
rename prim1_common alt_name
tempfile null_strata
save `null_strata', replace
restore


merge m:1 state year mode alt_name using `null_strata' 

order _merge strat_id psu_id psu_id id_code prim1_common group species_group alt choice primary_target mode
sort  strat_id psu_id psu_id id_code alt 
*browse if _merge==3 & choice==1
drop if _merge==3
drop _merge
*/

bysort group: egen n_choice=total(choice)
tab n_choice
assert n_choice==1
drop n_choice

svyset psu_id [pweight=wp_int], strata(strat_id) singleunit(certainty)

tab wave
tab alt_name wave if choice, row
tab alt_name open, row

drop rand n prim2_common area hrsf boat_hrs dist gear needs* note missingdoc reg_imputed_ma

replace ffdays2=. if inlist(ffdays2, 99, 98)
replace ffdays12=. if inlist(ffdays12, 999, 998)


* Generate species group

* 11th cut
gen species_group11=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group11=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group11=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group11=4 if inlist(alt_name,  "stripedbass", "bluefish" "littletunny")
replace species_group11=5 if inlist(alt_name,   "blueshark", "shortfinmako", "tuna" )

* 12th cut
gen species_group12=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group12=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group12=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group12=4 if inlist(alt_name,  "stripedbass", "bluefish", "littletunny", "tuna")
replace species_group12=5 if inlist(alt_name,  "blueshark", "shortfinmako")

* 13th cut
gen species_group13=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group13=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group13=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group13=4 if inlist(alt_name,  "stripedbass", "bluefish",  "tuna")
replace species_group13=5 if inlist(alt_name,  "blueshark", "shortfinmako", "littletunny")

* 14th cut
gen species_group14=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group14=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group14=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group14=4 if inlist(alt_name,  "stripedbass", "bluefish")
replace species_group14=5 if inlist(alt_name,  "blueshark", "shortfinmako",  "littletunny", "tuna")

* 15th cut
gen species_group15=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group15=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group15=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group15=4 if inlist(alt_name,  "stripedbass", "bluefish",  "littletunny")
replace species_group15=5 if inlist(alt_name,  "blueshark", "shortfinmako", "tuna")

* 16th cut
gen species_group16=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group16=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group16=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group16=4 if inlist(alt_name,  "stripedbass", "bluefish",  "littletunny")
replace species_group16=5 if inlist(alt_name,  "blueshark", "shortfinmako", "tuna")

* 17th cut
gen species_group17=1 if inlist(alt_name, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group17=2 if inlist(alt_name, "summerflounder", "winterflounder", "tautog")
replace species_group17=3 if inlist(alt_name, "blackseabass", "scup")
replace species_group17=4 if inlist(alt_name,  "stripedbass", "bluefish",  "littletunny")
replace species_group17=5 if inlist(alt_name,  "blueshark")
replace species_group17=6 if inlist(alt_name,  "shortfinmako")
replace species_group17=7 if inlist(alt_name,  "tuna")

preserve
bysort group alt_name: keep if _n==1
collapse (count) N=group, by(alt_name wave open)
sort alt_name wave open
list, sepby(alt_name wave)
restore


* Create only species x open variables that have open/closed variation
* Species-specific open effects, excluding cod
local open_species

foreach s of local identified_species {

    if "`s'"!="atlanticcod" {

        quietly count if alt_name=="`s'" & open==0 & choice==1
        local nclosed=r(N)

        quietly count if alt_name=="`s'" & open==1 & choice==1
        local nopen=r(N)

        di "`s': chosen closed = `nclosed'; chosen open = `nopen'"

        if `nclosed'>=2 & `nopen'>=2 {
            gen open_`s'=open*(alt_name=="`s'")
            local open_species `open_species' open_`s'
        }
        else di "`s' excluded: insufficient behavioral variation"
    }
}

* Cod month-specific effects
local open_vars

levelsof month, local(mnths)

foreach m of local mnths {
    quietly summarize open if alt_name=="atlanticcod" & month==`m', meanonly

    if r(N)>0 & r(min)==0 & r(max)==1 {
        gen open_atlanticcod_mnth`m'=open*(alt_name=="atlanticcod" & month==`m')
        local open_vars `open_vars' open_atlanticcod_mnth`m'
    }
}
}
di "Species open effects: `open_species'"
di "Cod monthly effects: `open_vars'"


* MNL
/*
asclogit choice `open_species' `open_vars' catch_avail_14d predicted_cost100 [pweight=wp_int], ///
    case(group) alternatives(alt) vce(cluster psu_id)
*/

* NL
*nlogit choice  `open_species' `open_vars' catch_avail_14d  predicted_cost100 [pweight=wp_int] || species_group12: || alt:, case(group) vce(cluster psu_id)
*estimates save $output_dir/nlogit_15alt_full.ster, replace

nlogit choice  `open_species' `open_vars' catch_avail_14d  predicted_cost100 [pweight=wp_int] || species_group17: || alt:, case(group) vce(cluster psu_id)
estimates save $output_dir/nlogit_15alt_full.ster, replace

/*
* Validation (a): in-sample predictions by year × species
predict double phat, pr hlevel(2)

bysort group: egen double psum = total(phat)
summ psum, detail

gen double pred_trips = wp_int*phat
gen double obs_trips  = wp_int*choice

preserve
collapse (sum) predicted_trips=pred_trips observed_trips=obs_trips, by(year alt_name)

gen error = predicted_trips-observed_trips
gen pct_error = 100*error/observed_trips if observed_trips>0
gen abs_pct_error = abs(pct_error)

format predicted_trips observed_trips error %15.0fc
format pct_error abs_pct_error %9.1f

sort alt_name year
list year alt_name observed_trips predicted_trips pct_error, sepby(alt_name) noobs

save "$output_dir\validation_a_insample.dta", replace
restore
*/
* Validation (b): estimate through 2024, predict 2025
nlogit choice `open_species' `open_vars' catch_avail_14d predicted_cost100 if year<=2024 [pweight=wp_int] ///
    || species_group13: || alt:, case(group) vce(cluster psu_id)

estimates save $output_dir/nlogit_2024.ster, replace

preserve
keep if year==2024
keep alt_name mode month day catch_avail_14d
collapse (mean) catch_avail_2024=catch_avail_14d, by(alt_name mode month day)
tempfile avail2024
save `avail2024'
restore

preserve
keep if year==2025

drop catch_avail_14d
merge m:1 alt_name mode month day using `avail2024', keep(master match) nogen
rename catch_avail_2024 catch_avail_14d
estimates restore nl_2024
predict double phat_2025, pb

bysort group: egen double psum=total(phat_2025)
summ psum
drop psum

gen double pred_trips=wp_int*phat_2025
gen double obs_trips=wp_int*choice

collapse (sum) predicted_trips=pred_trips observed_trips=obs_trips, by(alt_name)

gen error=predicted_trips-observed_trips
gen pct_error=100*error/observed_trips if observed_trips>0

format predicted_trips observed_trips error %15.0fc
format pct_error %9.1f

list alt_name observed_trips predicted_trips pct_error, noobs

save "$output_dir\validation_b_2025.dta", replace
restore




* Validation (c): train through 2016, predict 2017
nlogit choice `open_species' `open_vars' catch_avail_14d predicted_cost100 if year<=2016 [pweight=wp_int] ///
    || species_group13: || alt:, case(group) vce(cluster psu_id)

estimates store nl_2016
preserve
keep if year==2016
keep alt_name mode month day catch_avail_14d
collapse (mean) catch_avail_2016=catch_avail_14d, by(alt_name mode month day)
tempfile avail2016
save `avail2016'
restore

preserve
keep if year==2017

drop catch_avail_14d
merge m:1 alt_name mode month day using `avail2016', keep(master match) nogen
rename catch_avail_2016 catch_avail_14d
estimates restore nl_2016
predict double phat_2017, pb

gen double pred_trips=wp_int*phat_2017
gen double obs_trips=wp_int*choice

collapse (sum) predicted_trips=pred_trips observed_trips=obs_trips, by(alt_name)

gen error=predicted_trips-observed_trips
gen pct_error=100*error/observed_trips if observed_trips>0

list alt_name observed_trips predicted_trips pct_error, noobs

save "$output_dir\validation_c_2017.dta", replace
restore






matrix b0 = e(b)

estimates use $output_dir/nlogit10k.ster
matrix b0 = e(b)

nlogit choice open open_month* predicted_cost100 || species_group: || alt:, case(group) from(b0)
nlogit choice open open_atlanticcod open_blackseabass open_bluefish  open_haddock  ///
						   open_scup open_shortfinmako open_stripedbass open_summerflounder  ///
						   open_tuna open_winterflounder predicted_cost100 || species_group: || alt:, case(group)
nlogit choice open open_* predicted_cost100 || species_group: || alt:, case(group)

nlogit choice open predicted_cost100 alt*_wave*  || species_group: || alt:, case(group) vce(cluster psu_id)

nlogit choice open predicted_cost100 [pweight=wp_int] || species_group: || alt:, case(group)
nlogit choice open predicted_cost100 [pweight=wp_int] || species_group: || alt:, case(group) vce(cluster psu_id)

