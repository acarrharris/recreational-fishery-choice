

global input_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"


set seed 03211990

u "$input_dir\exp_svys_updated_MRIP_wts.dta", clear 
replace prim1_common=subinstr(lower(prim1_common)," ","",.)
replace prim2_common=subinstr(lower(prim2_common)," ","",.)

*keep relevent states
keep if inlist(st, 23, 33, 25, 44, 9, 36)

gen state = "MA" if st == 25
replace state = "ME" if st == 23
replace state = "NH" if st == 33
replace state = "CT" if st == 9
replace state = "RI" if st == 44
replace state = "NY" if st == 36

*WGOM site delineation 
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

/*
Collapsed fishing mode code 
1=Man-Made
2=Beach/Bank
3=Shore
4=Headboat
5=Charter Boat (sub_reg=6 or 7 & mode_f=7)
7=Private/Rental Boat
*/

gen mode1 = "sh" if inlist(mode_fx, "1", "2", "3")
replace mode1 = "pr" if inlist(mode_fx, "7")
replace mode1 = "fh" if inlist(mode_fx, "4", "5")
destring mode_fx, gen(mode_fx2)

*If prim1_common not specified, but prim2_common is specified, replace prim1_common with prim2_common
replace prim1_common=prim2_common if prim1_common=="" & prim2_common!=""
replace prim1_common="stripedbass" if (prim1_common=="atlanticmackerel" & prim2_common=="stripedbass")


* Compute total trip expenditure
* Note only aggregate expense categories that DO NOT depend on trip outcomes, i.e., exclude fish processing fees
* Also exlude costs in the "other" category (oth_exp)  
egen cost=rowtotal(bfuelexp afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp brentexp guideexp crewexp  feesexp giftsexp) 
mvencode cost, mv(0) override

* adjust 2017 observation by CPI scalar so all observations are in 2022 dollars
destring month, replace 

replace cost=cost*1.28 if year==2011 & month==1
replace cost=cost*1.28 if year==2011  & month==2
replace cost=cost*1.29 if year==2011 & month==3
replace cost=cost*1.29  if year==2011 & month==4
replace cost=cost*1.29 if year==2011 & month==5
replace cost=cost*1.31 if year==2011 & month==6
replace cost=cost*1.31 if year==2011 & month==7
replace cost=cost*1.31 if year==2011 & month==8
replace cost=cost*1.31 if year==2011 & month==9
replace cost=cost*1.32 if year==2011 & month==10
replace cost=cost*1.32 if year==2011 & month==11
replace cost=cost*1.32 if year==2011 & month==12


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

encode mode1, gen(mode)
destring area_x, replace

* indicate the subsample of interest 
/*
* Aggregate tuna species
*replace prim1_common="tuna" if inlist(prim1_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")

gen byte in_sample = (inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
                      inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
                      inlist(prim1_common, "summerflounder", "tautog", "tuna", "winterflounder")) & inlist(mode1, "pr", "fh") /*& area_s=="WGOM"*/
*/					  

replace prim1_common="littletunny_bonito" if inlist(prim1_common, "littletunny", "atlanticbonito")		   
replace  prim1_common="other" if (!inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") & ///
                    !inlist(prim1_common, "blueshark", "haddock", "pollock", "scup") & ///
                    !inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder"))
					  
* keep yellowfin and bluefin tuna separate					  
gen byte in_sample = (inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(prim1_common, "blueshark", "haddock",  "pollock", "scup") | ///
                    inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder")) & inlist(mode1, "pr", "fh") 

gen byte in_sample_cost = (inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(prim1_common, "blueshark", "haddock",  "pollock", "scup") | ///
                    inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder")) & inlist(mode1, "pr", "fh") & cost>0

gen byte in_sample_cost_other = (inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(prim1_common, "blueshark", "haddock",  "pollock", "scup") | ///
                    inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder", "other")) & inlist(mode1, "pr", "fh") & cost>0
			
replace var_id=strat_id if year==2011
svyset psu_id [pweight= sample_weight], strata(var_id) singleunit(certainty)

gen gom=1 if area_s=="WGOM"
replace gom=0 if area_s!="WGOM"

encode prim1_common, gen(primary_target)
svy, subpop(if in_sample_cost==1 & merge_econ==3): glm cost ib12.primary_target##i.mode, family(gamma) link(log)

estimates store cost_model
estimates save "$output_dir\trip_cost_model.ster", replace




predict double predicted_m1, mu



keep if e(sample) & in_sample_cost==1 & merge_econ==3
gen diff_m1 = predicted_m1 - cost
gen abs_diff_m1 = abs(diff_m1)
gen pct_diff_m1 = 100 * diff_m1 / cost if cost > 0
gen abs_pct_diff_m1 = abs(pct_diff_m1)
gen sq_diff_m1 = diff_m1^2
su abs_diff_m1

collapse (mean) cost predicted_* diff_* abs_diff_* pct_diff_* abs_pct_*  ///
         (sd) sd_diff_m1=diff_m1[aw=sample_weight]
		 
		 
		 , by(primary_target mode)
format predicted_* diff_* abs_diff_* %9.2fc
format pct_diff_* abs_pct_* %9.1f
list primary_target mode cost predicted_* diff_* pct_diff_*, sepby(primary_target mode) noobs 



list cost predicted_* diff_* pct_diff_*, noobs 



tempfile basedata
save `basedata', replace

gen byte ME_NH_MA=1 if inlist(st, 33, 23, 25)
mvencode ME_NH_MA, mv(0)

* compare survey-weighted observed versus model-predicted mean costs by species × mode
* random holdout validation within the pooled sample
set seed 03211990

tempfile results

clear
save `results', emptyok replace

forvalues iter = 1/10 {

   quietly {
        use `basedata', clear

        * Create common 80/20 training-holdout split
		gen double rand = runiform() if in_sample_cost==1
		bysort in_sample_cost primary mode_fx2 (rand): gen byte train = (_n <= floor(.80*_N)) if in_sample_cost==1
		replace train = 0 if in_sample_cost==1 & missing(train)	

        *------------------------------------------------------------
        * MODEL 1: 
        *------------------------------------------------------------
		svy, subpop(if in_sample_cost==1 &  train==1): glm cost ib13.primary_target i.mode_fx2, family(gamma) link(log)

		predict double predicted_m1, mu

		
        *------------------------------------------------------------
        * MODEL 2: 
        *------------------------------------------------------------
        svy, subpop(if in_sample_cost==1 &  train==1): glm cost ib13.primary_target##i.mode_fx2, family(gamma) link(log)
		
        predict double predicted_m2, mu

		
		*------------------------------------------------------------
        * MODEL 3: 
        *------------------------------------------------------------
        *svy, subpop(if in_sample_cost==1 &  train==1): glm cost ib13.primary_target##i.mode_fx2 i.st i.wave, family(gamma) link(log)
		
        *predict double predicted_m3, mu

		
        * Keep holdout observations only
        keep if in_sample_cost & train==0

        * Holdout sample sizes by species x mode
        bysort primary_target: gen n_holdout = _N

		rename cost observed_cost 
		
		keep sample_weight primary_target mode_fx2 observed_cost st  wave predicted_* 
		
        gen iteration = `iter'

        append using `results'
        save `results', replace
    }

}

use `results', clear
sort iteration primary_target 


	* Holdout survey weight
		*egen double holdout_weight = total(sample_weight), by(primary_target mode_fx2)		
		
        * Survey-weighted observed and predicted means
        *collapse (mean) observed_cost=cost predicted_m1=pred_m1 predicted_m2=pred_m2 predicted_m3=pred_m3 (first) n_holdout holdout_weight [pweight=sample_weight], by(primary_target mode_fx2)

        * Prediction errors
        gen diff_m1 = predicted_m1 - observed_cost
        gen diff_m2 = predicted_m2 - observed_cost
        gen diff_m3 = predicted_m3 - observed_cost

        gen abs_diff_m1 = abs(diff_m1)
        gen abs_diff_m2 = abs(diff_m2)
        gen abs_diff_m3 = abs(diff_m3)

        gen pct_diff_m1 = 100 * diff_m1 / observed_cost if observed_cost > 0
        gen pct_diff_m2 = 100 * diff_m2 / observed_cost if observed_cost > 0
        gen pct_diff_m3 = 100 * diff_m3 / observed_cost if observed_cost > 0

        gen abs_pct_diff_m1 = abs(pct_diff_m1)
        gen abs_pct_diff_m2 = abs(pct_diff_m2)
        gen abs_pct_diff_m3 = abs(pct_diff_m3)
		
		
gen sq_diff_m1 = diff_m1^2
gen sq_diff_m2 = diff_m2^2
gen sq_diff_m3 = diff_m3^2

su abs_diff_m1
su abs_diff_m2
su abs_diff_m3

preserve
collapse (mean) observed_cost predicted_* diff_* abs_diff_* pct_diff_* abs_pct_*  ///
         (sd) sd_diff_m1=diff_m1 sd_diff_m2=diff_m2 sd_diff_m3=diff_m3, by(primary_target mode_fx2)
format predicted_* diff_* abs_diff_* %9.2fc
format pct_diff_* abs_pct_* %9.1f
list primary_target mode_fx2 observed_cost predicted_* diff_* pct_diff_*, sepby(primary_target mode_fx2) noobs 
restore

preserve
collapse (mean) mae_m1=abs_diff_m1 mae_m2=abs_diff_m2 mae_m3=abs_diff_m3  ///
						mse_m1=sq_diff_m1 mse_m2=sq_diff_m2 mse_m3=sq_diff_m3, by(iteration)
gen rmse_m1 = sqrt(mse_m1)
gen rmse_m2 = sqrt(mse_m2)
gen rmse_m3 = sqrt(mse_m3)

summarize mae_m1 mae_m2 mae_m3 rmse_m1 rmse_m2  rmse_m3
gen m2_better_mae = (mae_m2 < mae_m1) & (mae_m2 < mae_m3)
gen m2_better_rmse = (rmse_m2 < rmse_m1) &  (rmse_m2 < rmse_m3)

gen m3_better_mae = (mae_m3 < mae_m1) & (mae_m3 < mae_m2)
gen m3_better_rmse = (rmse_m3 < rmse_m1) &  (rmse_m3 < rmse_m2)

summarize m2_better_mae m2_better_rmse m3_better_mae m3_better_rmse
restore

preserve
collapse (mean) wmae_m1=abs_diff_m1 wmae_m2=abs_diff_m2 wmae_m3=abs_diff_m3  ///
						wmse_m1=sq_diff_m1 wmse_m2=sq_diff_m2 wmse_m3=sq_diff_m3 /// 
						[aw=sample_weight], by(iteration)
gen wrmse_m1 = sqrt(wmse_m1)
gen wrmse_m2 = sqrt(wmse_m2)
gen wrmse_m3 = sqrt(wmse_m3)

summarize wmae_m1 wmae_m2 wmae_m3 wrmse_m1 wrmse_m2 wrmse_m3
gen m1_better_wmae = (wmae_m1 < wmae_m2) &  (wmae_m1 < wmae_m3)
gen m1_better_wrmse = (wrmse_m1 < wrmse_m2) & (wrmse_m1 < wrmse_m3)

gen m2_better_wmae = (wmae_m2 < wmae_m1) &  (wmae_m2 < wmae_m3)
gen m2_better_wrmse = (wrmse_m2 < wrmse_m1) & (wrmse_m2 < wrmse_m3)

gen m3_better_wmae = (wmae_m3 < wmae_m1) &  (wmae_m3 < wmae_m2)
gen m3_better_wrmse = (wrmse_m3 < wrmse_m1) & (wrmse_m3 < wrmse_m2)

summarize m1_better_wmae  m2_better_wmae m3_better_wmae m1_better_wrmse m2_better_wrmse m3_better_wrmse
restore

su diff_m1
su diff_m2
su diff_m3

save "$output_dir\cost_model_holdout_results.dta", replace

u "$output_dir\cost_model_holdout_results.dta", clear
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
local species atlanticbonito atlanticcod atlanticmackerel blackseabass ///
    bluefintuna bluefish blueshark haddock littletunny pollock scup ///
    stripedbass summerflounder tautog winterflounder
local names `" "Bonito" "Atlantic cod" "Mackerel" "Black sea bass" Bluefin tuna" "Bluefish" "Blue shark" "Haddock" "Little tunny"  "Pollock" "Scup" Striped bass"  "Summer flounder" "Tautog" "Winter flounder" "'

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
    label define `mode_vlabel' `fh_code' "for-hire", modify
}
if "`pr_code'" != "" {
    label define `mode_vlabel' `pr_code' "private", modify
}


capture drop mode_fx2
destring mode_fx, generate(mode_fx2)

label define mode_fx_lbl 4 "headboat" 5 "charter" 7 "private", replace
label values mode_fx2 mode_fx_lbl
label variable mode_fx2 "fishing mode"



* Define category labels and attach them to area_x.
label define fishing_area_lbl 1 "State waters" 2 "Offshore waters" 5 "Inland waters", replace
label values area_x fishing_area_lbl
label variable area_x "Fishing area"

* Verify the labels.
tabulate area_x if in_sample == 1, missing

* Identify the existing reference categories.
local species_ref : label (primary_target) 59
quietly summarize mode_fx2 if in_sample == 1, meanonly
local mode_base = r(min)
local mode_ref : label (mode_fx2) `mode_base'

quietly summarize area_x if in_sample == 1, meanonly
local area_x_base = r(min)
local area_x_ref : label (area_x) `area_x_base'
 
 label define trip_cost_state_lbl 9 "Connecticut" 23 "Maine" 25 "Massachusetts" ///
    33 "New Hampshire" 36 "New York" 44 "Rhode Island", replace
label values st trip_cost_state_lbl
label variable st "State"
*------------------------------------------------------------------------------
* Preferred model and labeled results table
*------------------------------------------------------------------------------

svy, subpop(if in_sample == 1): glm cost ib59.primary_target ib59.primary_target#i.mode_fx2  i.st, family(poisson) link(log)

preserve
keep if e(sample) & in_sample==1 & sample_weight>0 & sample_weight<.
rename prim1_common alt_name
contract alt_name mode_fx2, freq(cost_cell_n)
isid alt_name mode_fx2
save "$output_dir/trip_cost_mode_support.dta", replace
restore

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

	 
			 
preserve
keep if e(sample) & in_sample==1 & sample_weight>0 & sample_weight<.
keep prim1_common primary_target
duplicates drop
rename prim1_common alt_name
isid primary_target
isid alt_name
save "$output_dir\trip_cost_species_codes.dta", replace
restore
