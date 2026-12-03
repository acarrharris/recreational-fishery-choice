


global input_dir "E:\Lou_projects\new_mrip_data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

global yearlist  2011 2017 2022 
global wavelist 1 2 3 4 5 6
					   
/*catchlist -- this assembles then names of files that are needed in the catchlist */
/*Check to see if the file exists */	/* If the file exists, add the filename to the list if there are observations */
global catchlist
foreach year of global yearlist{
	foreach wave of global wavelist{
	capture confirm file "catch_`year'`wave'.dta"
	if _rc==0{
		use "catch_`year'`wave'.dta", clear
		quietly count
		scalar tt=r(N)
		if scalar(tt)>0{
			global catchlist "$catchlist "catch_`year'`wave'.dta" " 
		}
		else{
		}
	}
	else{
	}
	
}
}

/*Triplist -- this assembles then names of files that are needed in the Triplist */
/*Check to see if the file exists */	/* If the file exists, add the filename to the list if there are observations */
global triplist
foreach year of global yearlist{
	foreach wave of global wavelist{
	capture confirm file "trip_`year'`wave'.dta"
	if _rc==0{
		use "trip_`year'`wave'.dta", clear
		quietly count
		scalar tt=r(N)
		if scalar(tt)>0{
			global triplist "$triplist "trip_`year'`wave'.dta" " 
		}
		else{
		}
	}
	else{
	}
	
}
}




* Pull in MRIP data
	
global input_dir "E:\Lou_projects\new_mrip_data"
cd $input_dir

clear
mata: mata clear

dsconcat $triplist
sort year strat_id psu_id id_code
*replace common=subinstr(lower(common)," ","",.)
replace var_id=strat_id if strmatch(var_id,"")

*gen state = "MA" if st == 25
*keep if state=="MA"
keep if inlist(st, 9,10,13,23,24,25,33,34,36,37,44,45,51)
drop if month=="99"
drop if strmatch(id_code, "*x*")==1
ds

tempfile mrip_catch
save `mrip_catch', replace 


/******************************************************************************/
/******************************************************************************/
/* Section A: Load and clean the survey expenditure data */
/******************************************************************************/
/******************************************************************************/
global input_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

use "$input_dir\gulf_atl_2022.dta", clear
gen int exp_survey_year = 2022
renvarlab *, lower
tempfile data2022
save `data2022', replace

use "$input_dir\atl_states_2017_expsurvey.dta", clear
gen int exp_survey_year = 2017
renvarlab *, lower
ds cnty prt_code wp_int var_id i1 intcd intv intsite peo_trav peo_fish, not
local varlist `r(varlist)'
tempfile data2017
save `data2017', replace


u "E:\Lou_projects\NOAA_exp_svy_data\trip_master_final.dta", clear 
rename species1 prim1
rename species2 prim2
renvarlab *, lower
gen econ=1
gen int exp_survey_year = 2011


local vars afuelexp   arentexp      ptransexp   lodgexp  grocexp   restexp   baitexp   iceexp    parkexp   bfuelexp   brentexp   guideexp   crewexp   procexp feesexp    giftsexp
foreach v of local vars{
	replace `v'= `v'2 if `v'==. & `v'2!=.
}

keep `varlist'

append using `data2017'
append using `data2022'
keep if inlist(st, 9,10,13,23,24,25,33,34,36,37,44,45,51)


egen cost=rowtotal(afuelexp   arentexp      ptransexp   lodgexp  grocexp   restexp   baitexp   iceexp    parkexp   bfuelexp   brentexp   guideexp   crewexp   procexp feesexp    giftsexp)
/*
egen cost1=rowtotal(afuelexp1 arentexp1  ptransexp1 lodgexp1 grocexp1 restexp1 baitexp1 iceexp1 parkexp1  bfuelexp1 brentexp1 guideexp1 crewexp1 procexp1 feesexp1 giftsexp1  )
egen cost2=rowtotal(afuelexp2 arentexp2  ptransexp2 lodgexp2 grocexp2 restexp2 baitexp2 iceexp2 parkexp2  bfuelexp2 brentexp2 guideexp2 crewexp2 procexp2 feesexp2 giftsexp2  )

egen cost_nmissing=rowmiss(afuelexp   arentexp      ptransexp   lodgexp  grocexp   restexp   baitexp   iceexp    parkexp   bfuelexp   brentexp   guideexp   crewexp   procexp feesexp    giftsexp)
egen cost1_nmissing=rowmiss(afuelexp1 arentexp1  ptransexp1 lodgexp1 grocexp1 restexp1 baitexp1 iceexp1 parkexp1  bfuelexp1 brentexp1 guideexp1 crewexp1 procexp1 feesexp1 giftsexp1  )
egen cost2_nmissing=rowmiss(afuelexp2 arentexp2  ptransexp2 lodgexp2 grocexp2 restexp2 baitexp2 iceexp2 parkexp2  bfuelexp2 brentexp2 guideexp2 crewexp2 procexp2 feesexp2 giftsexp2  )
*/


keep `varlist'

tab exp_survey_year status, missing
tab status bad_obs, missing
tab exp_survey_year bad_obs, missing


*gen state = "MA" if st == 25
*keep if state=="MA"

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

mvencode afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp bfuelexp brentexp guideexp crewexp procexp feesexp giftsexp  , mv(0) override
egen total_cost=rowtotal(afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp bfuelexp brentexp guideexp crewexp procexp feesexp giftsexp  ) 

local exp_vars
foreach v in year wave month mode  cnty intsite  {
    capture confirm variable `v'
    if !_rc {
        rename `v' exp_`v'
        local exp_vars `exp_vars' exp_`v'
    }
}

rename sample_wt exp_weight_delivered

keep id_code total_cost exp_survey_year `exp_vars'  status nights nights_a days primfish  econ intercept bad_obs dom_id good_obs  exp_weight_delivered st ///
		afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp bfuelexp brentexp guideexp crewexp procexp feesexp giftsexp  othexp



isid id_code

merge 1:m st id_code using `mrip_catch', keep(2 3) gen(merge_econ)

* Verify one row per intercept and valid updated MRIP base weights.
*missing bad_obs means there was no expenditre survey record for these trips. We still need to keep their trip weight for redistribution
isid id_code
assert !missing(wp_int) & wp_int >= 0
assert inlist(bad_obs, 0, 1) if merge_econ == 3


* Only matched expenditure trips flagged bad_obs donate.
* Other matched trips and all MRIP-only trips can receive weight.
gen byte donates_wt = merge_econ == 3 & bad_obs == 1
gen double recipient_base_wt = cond(donates_wt, 0, wp_int)

local wt_cell year wave st sub_reg mode_fx area_x
bysort `wt_cell': egen double cell_wt_all = total(wp_int)
bysort `wt_cell': egen double cell_wt_eligible = total(recipient_base_wt)

* Recipients keep their own weight plus a proportional share of donor weight.
* Donors and trips in cells with no positive recipient weight stay at zero.
gen double sample_weight = 0
replace sample_weight = recipient_base_wt * (cell_wt_all / cell_wt_eligible) ///
    if !donates_wt & cell_wt_eligible > 0

assert sample_weight == 0 if donates_wt
bysort `wt_cell': egen double check_cell_wt_all = total(sample_weight)
assert abs(check_cell_wt_all - cell_wt_all) <= 1e-8 * max(1, cell_wt_all) ///
    if cell_wt_eligible > 0

* Count cells with weight that cannot be redistributed.
egen byte tag_wt_cell = tag(`wt_cell'), missing
count if tag_wt_cell & cell_wt_all > 0 & cell_wt_eligible == 0
list `wt_cell' cell_wt_all ///
    if tag_wt_cell & cell_wt_all > 0 & cell_wt_eligible == 0, noobs

* Check the overall balance before restricting to expenditure records.
quietly summarize wp_int, meanonly
local original = r(sum)

quietly summarize sample_weight, meanonly
local updated = r(sum)

quietly summarize wp_int if cell_wt_eligible == 0, meanonly
local unallocated = cond(r(N) > 0, r(sum), 0)

display "Original MRIP weight:  " %18.2fc `original'
display "Updated MRIP weight:   " %18.2fc `updated'
display "Unallocated weight:    " %18.2fc `unallocated'

assert abs(`original' - `updated' - `unallocated') <= 1e-8 * max(1, `original')

browse if abs(cell_wt_all-check_cell_wt_all) >1

/// four expenditure_survey-MRIP matched observations with bad_obs==1 are 
/// the sole observations in their respective wt_cell, so their wp_int cannot be 
/// reallocated anywhere. Their final sample_weight is missing 
/// (recoded below to zero) and their original wp_int is excluded. 


*keep if merge_econ==3

drop check_cell_wt_all cell_wt_eligible cell_wt_all good_obs bad_obs exp* dom_id imp_rec donates_wt recipient_base_wt  tag_wt_cell

save "$input_dir\exp_svys_updated_MRIP_wts.dta", replace

