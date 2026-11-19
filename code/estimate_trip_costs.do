

global input_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"


set seed 03211990

/******************************************************************************/
/******************************************************************************/
/* Section A: Load and clean the survey expenditure data */
/******************************************************************************/
/******************************************************************************/


*2022 data
u "$input_dir\gulf_atl_2022.dta", clear
tempfile data2022
save `data2022', replace 


*2017 data
u "$input_dir\atl_states_2017_expsurvey.dta", clear
append using  `data2022'
renvarlab *, lower


* As per Sabrina Lovell, run the following code before using the 2022 data (here we replicate the approach for 2017 data). 
* Code sets certain expenditure variables to missing depending on the trip mode. 

* Begin Sabrina's code recommendation:
* For-Hire trips: set boat fuel and boat rental to missing
replace bfuelexp = . if mode == "For-Hire"
replace brentexp = . if mode == "For-Hire"

* Private Boat trips: set guide costs and crew tips to missing
replace guideexp = . if mode == "Private Boat"
replace crewexp  = . if mode == "Private Boat"

* Shore trips: set all of those to missing
replace bfuelexp = . if mode == "Shore"
replace crewexp  = . if mode == "Shore"
replace guideexp = . if mode == "Shore"
replace brentexp = . if mode == "Shore"
* End Sabrina's code recommendation

mvencode afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp bfuelexp brentexp guideexp crewexp procexp feesexp giftsexp  othexp, mv(0) override

/*replace some non-trip expenses included in "other" category as zero
replace othexp=0 if inlist(oth_cat, "2 LICENSES", "BOAT REPAIR", "Boat Towing", "CART", "FISHING LICENSE")
replace othexp=0 if inlist(oth_cat,"LICENSE", "LICENSES", "MONEY SPENT AT CASINO", "NEW ROD", "SEATOW", "SPA", "HAT")
replace othexp=0 if inlist(oth_cat,"ALL WATERS LICENSE", "ANGLER GOT A SPEEDING TICKET", "BOAT CLEANING", "CASINOS", "ENTERTAINMENT")
replace othexp=0 if inlist(oth_cat,"FIREWOOD", "POOL", "REGISTRATION", "SUNGLASSES", "TAKING BOAT TO CAR WASH", "WATER PARK", "WOOD")
*/

*keep relevent states
keep if inlist(st, 23, 33, 25, 44, 9, 36)



gen state = "MA" if st == 25
replace state = "ME" if st == 23
replace state = "NH" if st == 33


preserve
import delimited using "E:\Lou_projects\groundfishRDM\2027_mgt_cycle\miscellaneous\MRIP_COD_ALL_SITE_LIST.csv", clear
keep if inlist(state, "MA", "ME")
keep state intsite nmfs_stock_area nmfs_stat_area
sort intsite nmfs_stock_area
replace nmfs_stock_area = "WGOM" if inlist(nmfs_stat_area, 521, 526, 541, 514, 513, 515)
replace nmfs_stock_area = "XX" if !inlist(nmfs_stat_area, 521, 526, 541, 514, 513, 515)
keep nmfs_stock_area intsite nmfs_stat_area state
duplicates drop
tempfile mrip_sites
save `mrip_sites', replace
restore

merge m:1 intsite state using `mrip_sites', keep(1 3)
drop _merge

gen str3 area_s = "XX"
replace area_s = "WGOM" if st == 33
replace area_s = nmfs_stock_area if inlist(st,25 ,23)



gen mode1 = "sh" if inlist(mode_fx, "1", "2", "3")
replace mode1 = "pr" if inlist(mode_fx, "7")
replace mode1 = "fh" if inlist(mode_fx, "4", "5")
drop mode 
encode mode_fx, gen(mode_fx2)



*merge prim1 (numeric id for species) to prim1_common (common_name identified) in order to estimates trip costs for the species of interest, rather than for all species
merge m:1 prim1 using "$input_dir\prim1.dta", keep(1 3) nogen 


* Compute total trip expenditure
* Note only aggregate expense categories that DO NOT depend on trip outcomes, i.e., exclude fish processing fees
egen cost=rowtotal(bfuelexp afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp brentexp guideexp crewexp  feesexp giftsexp othexp) 

replace prim1_common="tuna" if inlist(prim1_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")

svyset psu_id [pweight= sample_wt], strata(var_id) singleunit(certainty)


* adjust 2017 observation by CPI scalar so all observations are in 2022 dollars
destring month, replace 

replace cost=cost*1.16 if year==2017 & month==1
replace cost=cost*1.16 if year==2017  & month==2
replace cost=cost*1.18 if year==2017 & month==3
replace cost=cost*1.18  if year==2017 & month==4
replace cost=cost*1.19 if year==2017 & month==5
replace cost=cost*1.21 if year==2017 & month==6
replace cost=cost*1.21 if year==2017 & month==7
replace cost=cost*1.21 if year==2017 & month==8
replace cost=cost*1.20 if year==2017 & month==9
replace cost=cost*1.21 if year==2017 & month==10
replace cost=cost*1.21 if year==2017 & month==11
replace cost=cost*1.20 if year==2017 & month==12

gen species_group=1 if inlist(prim1_common, "atlanticcod", "haddock", "pollock", "acadianredfish")
replace species_group=2 if inlist(prim1_common, "tuna", "blueshark", "shortfinmako")
replace species_group=3 if inlist(prim1_common, "summerflounder", "winterflounder", "stripedbass", "tautog", "bluefish", "littletunny")
replace species_group=4 if inlist(prim1_common, "blackseabass", "scup")
encode prim1_common, gen(primary_target)
encode mode1, gen(mode)
destring area_x, replace


svyset psu_id [pweight= sample_wt], strata(var_id) singleunit(certainty)

* indicate the subsample of interest 
gen byte in_sample = (inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
                      inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
                      inlist(prim1_common, "summerflounder", "tautog", "tuna", "winterflounder")) & inlist(mode1, "pr", "fh")
					  
keep if in_sample					  
keep if inlist(st, 23, 33, 25)
keep if area_s=="WGOM"
drop if bad
keep  psu_id strat_id id_code cost prim1_common var_id

preserve
u "$output_dir\choice_data_master15.dta", clear 
keep if choice==1
keep if inlist(year, 2022, 2017)
tempfile base 
save `base', replace 
restore

merge 1:1  psu_id strat_id id_code prim1_common using  `base'

tempfile basedata
save `basedata', replace 


* Check domain
tab in_sample
tab primary_target mode if in_sample==1, missing
tab month if in_sample==1, missing

* Check model-variable missingness inside domain
misstable summarize cost primary_target mode month if in_sample==1

* Check survey variables
misstable summarize sample_wt psu_id var_id

/*
* Estimation simple model first
svy, subpop(if in_sample==1): glm cost i.mode, family(poisson) link(log)

* Add species
svy, subpop(if in_sample==1): glm cost i.mode ib8.primary_target, family(poisson) link(log)

* Add month
svy, subpop(if in_sample==1): glm cost i.mode ib8.primary_target i.wave, family(poisson) link(log)

* Finally test interaction
svy, subpop(if in_sample==1): glm cost i.mode##ib8.primary_target i.wave, family(poisson) link(log)
*/


* compare survey-weighted observed versus model-predicted mean costs by species × mode
* random holdout validation within the pooled sample
set seed 03211990



tempfile results
clear
save `results', emptyok replace

forvalues iter = 1/100 {

   quietly {
        use `basedata', clear

        * Create common 80/20 training-holdout split
		gen double rand = runiform() if in_sample==1
		bysort primary_target mode (rand): gen byte train = (_n <= floor(.80*_N)) if in_sample==1
		replace train = 0 if in_sample==1 & missing(train)	

        *------------------------------------------------------------
        * MODEL 1: additive species + mode + wave
        *------------------------------------------------------------
        *svy, subpop(if in_sample==1 & train==1): glm cost ib8.primary_target i.mode i.area_x i.wave, family(poisson) link(log)

		*predict double pred_m1, mu

        svy, subpop(if in_sample==1 &  train==1): glm cost ib8.primary_target##i.mode_fx2 i.area_x i.wave, family(poisson) link(log)
		
		predict double pred_m1, mu
        *------------------------------------------------------------
        * MODEL 2: species x mode interaction + wave
        *------------------------------------------------------------
        svy, subpop(if in_sample==1 &  train==1): glm cost ib8.primary_target##i.mode i.area_x i.wave, family(poisson) link(log)
		
        predict double pred_m2, mu

        * Keep holdout observations only
        keep if in_sample & train==0

        * Holdout sample sizes by species x mode
        bysort primary_target: gen n_holdout = _N

		* Holdout survey weight
		egen double holdout_weight = total(sample_wt), by(primary_target mode_fx2)		
		
        * Survey-weighted observed and predicted means
        collapse (mean) observed_cost=cost predicted_m1=pred_m1 predicted_m2=pred_m2 (first) n_holdout holdout_weight [pweight=sample_wt], by(primary_target mode_fx2)

        * Prediction errors
        gen diff_m1 = predicted_m1 - observed_cost
        gen diff_m2 = predicted_m2 - observed_cost

        gen abs_diff_m1 = abs(diff_m1)
        gen abs_diff_m2 = abs(diff_m2)

        gen pct_diff_m1 = 100 * diff_m1 / observed_cost if observed_cost > 0
        gen pct_diff_m2 = 100 * diff_m2 / observed_cost if observed_cost > 0

        gen abs_pct_diff_m1 = abs(pct_diff_m1)
        gen abs_pct_diff_m2 = abs(pct_diff_m2)

        gen iteration = `iter'

        append using `results'
        save `results', replace
    }

}

use `results', clear
sort iteration primary_target 

gen sq_diff_m1 = diff_m1^2
gen sq_diff_m2 = diff_m2^2


preserve
collapse (mean) observed_cost predicted_m1 predicted_m2 diff_m1 diff_m2 abs_diff_m1 abs_diff_m2 pct_diff_m1 pct_diff_m2 abs_pct_diff_m1 abs_pct_diff_m2 ///
         (sd) sd_diff_m1=diff_m1 sd_diff_m2=diff_m2, by(primary_target mode_fx2)
format observed_cost predicted_m1 predicted_m2 diff_m1 diff_m2 abs_diff_m1 abs_diff_m2 %9.2fc
format pct_diff_m1 pct_diff_m2 abs_pct_diff_m1 abs_pct_diff_m2 %9.1f
list primary_target mode_fx2 observed_cost predicted_m1 predicted_m2 diff_m1 diff_m2 abs_pct_diff_m1 abs_pct_diff_m2, sepby(primary_target mode_fx2) noobs 
restore



preserve
collapse (mean) mae_m1=abs_diff_m1 mae_m2=abs_diff_m2 mse_m1=sq_diff_m1 mse_m2=sq_diff_m2, by(iteration)
gen rmse_m1 = sqrt(mse_m1)
gen rmse_m2 = sqrt(mse_m2)
summarize mae_m1 mae_m2 rmse_m1 rmse_m2
gen m2_better_mae = mae_m2 < mae_m1
gen m2_better_rmse = rmse_m2 < rmse_m1
summarize m2_better_mae m2_better_rmse
restore

preserve
collapse (mean) wmae_m1=abs_diff_m1 wmae_m2=abs_diff_m2 wmse_m1=sq_diff_m1 wmse_m2=sq_diff_m2 [aw=holdout_weight], by(iteration)
gen wrmse_m1 = sqrt(wmse_m1)
gen wrmse_m2 = sqrt(wmse_m2)
summarize wmae_m1 wmae_m2 wrmse_m1 wrmse_m2
gen m2_better_wmae = wmae_m2 < wmae_m1
gen m2_better_wrmse = wrmse_m2 < wrmse_m1
summarize m2_better_wmae m2_better_wrmse
restore


save "$output_dir\cost_model_holdout_results.dta", replace
*/
*------------------------------------------------------------------------------
* Label model variables and categories
*------------------------------------------------------------------------------

label variable cost           "Trip expenditure (2022 dollars)"
label variable primary_target "Primary target species"
label variable mode           "Fishing mode"
label variable area_x         "Fishing area"
label variable wave           "Two-month wave"

* Apply readable species labels without assuming their encoded numeric values.
local species atlanticcod haddock pollock acadianredfish tuna blueshark shortfinmako summerflounder winterflounder stripedbass tautog bluefish littletunny blackseabass scup
local names `" "Atlantic cod" "Haddock" "Pollock" "Acadian redfish" "Tuna" "Blue shark" "Shortfin mako" "Summer flounder" "Winter flounder" "Striped bass" "Tautog" "Bluefish" "Little tunny" "Black sea bass" "Scup" "'

local species_vlabel : value label primary_target
local j = 0
foreach s of local species {
    local ++j
    local nice : word `j' of `names'
    quietly levelsof primary_target if prim1_common == "`s'", local(code)
    if "`code'" != "" {
        label define `species_vlabel' `code' "`nice'", modify
    }
}

local mode_vlabel : value label mode
quietly levelsof mode if mode1 == "fh", local(fh_code)
quietly levelsof mode if mode1 == "pr", local(pr_code)
if "`fh_code'" != "" {
    label define `mode_vlabel' `fh_code' "For-hire", modify
}
if "`pr_code'" != "" {
    label define `mode_vlabel' `pr_code' "Private boat", modify
}


* Define category labels and attach them to area_x.
label define fishing_area_lbl 1 "State waters" 2 "Offshore waters" 5 "Inland waters", replace
label values area_x fishing_area_lbl
label variable area_x "Fishing area"

* Verify the labels.
tabulate area_x if in_sample == 1, missing

* Identify the existing reference categories.
local species_ref : label (primary_target) 39
quietly summarize mode if in_sample == 1, meanonly
local mode_base = r(min)
local mode_ref : label (mode) `mode_base'

quietly summarize area_x if in_sample == 1, meanonly
local area_x_base = r(min)
local area_x_ref : label (area_x) `area_x_base'
 
*------------------------------------------------------------------------------
* Preferred model and labeled results table
*------------------------------------------------------------------------------

svy, subpop(if in_sample == 1): glm cost ib39.primary_target##i.mode i.area_x i.wave, family(poisson) link(log)


* Mean validation metrics across 80/20 holdout splits.
estadd scalar cv_mae_equal  = 55.98
estadd scalar cv_rmse_equal = 106.70
estadd scalar cv_mae_trip   = 11.16
estadd scalar cv_rmse_trip  = 18.39

estimates store cost_model
estimates save "$output_dir\trip_cost_model.ster", replace


ereturn list
esttab cost_model using "$output_dir\cost_model_results.rtf", replace ///
    cells("b(star fmt(3)) se(par fmt(3))") ///
    label interaction(" x ") nobaselevels noomitted ///
    order(*.primary_target *.mode *.primary_target#*.mode *.area_x *.wave _cons) ///
    collabels("Coefficient" "Survey SE") nomtitles nonumbers ///
	stats(N_sub cv_mae_equal cv_rmse_equal cv_mae_trip cv_rmse_trip , fmt(%12.0fc  %9.2f %9.2f %9.2f %9.2f ) ///
    labels("Observations in estimation subpopulation" ///
           "Holdout MAE: equal cell weights ($)" ///
           "Holdout RMSE: equal cell weights ($)" ///
           "Holdout MAE: trip weights ($)" ///
           "Holdout RMSE: trip weights ($)"))  ///
		   star(* 0.10 ** 0.05 *** 0.01) ///
    title("Survey-weighted model of recreational fishing trip expenditure") ///
    addnotes("Dependent variable: trip expenditure in 2022 dollars." ///
             "GLM with a log link and Poisson variance function." ///
             "Reference target species: `species_ref'. Reference fishing mode: `mode_ref'." "Reference fishing area : `area_x_ref'" ///
             "Standard errors account for survey weights, strata, and primary sampling units." ///
             "Species coefficients apply to the reference mode; interactions are additional effects for the other mode." ///
             "* p<0.10; ** p<0.05; *** p<0.01.")

svy, subpop(if in_sample == 1): glm cost ib8.primary_target##i.mode i.area_x i.wave, family(poisson) link(log)
			 
			 
preserve
keep if in_sample==1
keep prim1_common primary_target
duplicates drop
rename prim1_common alt_name
isid primary_target
isid alt_name
save "$output_dir\trip_cost_species_codes.dta", replace
restore
