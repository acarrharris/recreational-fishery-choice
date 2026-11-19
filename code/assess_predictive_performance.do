qui{
version 17
clear 
set more off

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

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
              observed_trips_lb observed_trips_ub) ///
    keep(1 3) generate(merge_observed)

tabulate merge_observed

* Stop if any predictions lack corresponding MRIP estimates.
*assert merge_observed==3
drop merge_observed
mvencode observed*, mv(0) override


keep if year>=2020

* Check that each model-year-month contains one row per alternative.
isid model year month1 prim1_common

* Check predicted shares.
bysort model year month1: egen double predicted_share_sum=total(predicted_share)
assert abs(predicted_share_sum-1)<1e-6
drop predicted_share_sum

* Bootstrap-mean shares should also be approximately compositional.
bysort model year month1: egen double observed_share_sum=total(observed_share_boot_mean)
summarize observed_share_sum, detail
drop observed_share_sum

* Cell-level prediction errors.
gen double share_error=predicted_share-observed_share_boot_mean
gen double abs_share_error=abs(share_error)
gen double sq_share_error=share_error^2

gen double trip_error=predicted_trips-observed_trips_boot_mean
gen double abs_trip_error=abs(trip_error)
gen double sq_trip_error=trip_error^2

tempfile cell_errors
save `cell_errors', replace


* Monthly TVD calculations
preserve

collapse ///
    (sum) sum_abs_share_error=abs_share_error ///
          sum_abs_trip_error=abs_trip_error ///
          month_observed_trips=observed_trips_boot_mean ///
          month_predicted_trips=predicted_trips, ///
    by(model year month1)

* Conventional share TVD.
gen double tvd_share=0.5*sum_abs_share_error

* This is measured in trips and is not bounded between zero and one.
gen double tvd_trips=0.5*sum_abs_trip_error

/*
* Weight months according to observed forecast-year trips.
bysort model year: egen double annual_observed_trips=total(month_observed_trips)

assert annual_observed_trips>0

gen double month_weight=month_observed_trips/annual_observed_trips

* Confirm that monthly weights sum to one within model-year.
bysort model year: egen double weight_sum=total(month_weight)
assert abs(weight_sum-1)<1e-6
drop weight_sum

gen double weighted_monthly_tvd=month_weight*monthly_tvd
*/
* First summarize months within each forecast year.
collapse ///
    (mean) tvd_share  tvd_trips ///
    (count) n_months=month1, ///
    by(model year)

tempfile tvd_by_year
save `tvd_by_year', replace

* Then summarize performance across forecast years.
collapse ///
    (mean) tvd_share  tvd_trips  ///
	(sd) sd_tvd_share =tvd_share  sd_tvd_trips=tvd_trips ///
    (count) n_forecasts=year, ///
    by(model)

sort  tvd_share  tvd_trips

tempfile tvd
save `tvd', replace

restore

collapse ///
    (mean) me_share = share_error ///
				me_trips=trip_error ///
				mae_share=abs_share_error ///
           mse_share=sq_share_error ///
           mae_trips=abs_trip_error ///
           mse_trips=sq_trip_error ///
    (count) n_cells=abs_share_error, ///
    by(model year)

gen double rmse_share=sqrt(mse_share)
gen double rmse_trips=sqrt(mse_trips)

tempfile accuracy_by_year
save `accuracy_by_year', replace

collapse ///
    (mean) me_share me_trips ///
			mae_share   mae_trips ///
           rmse_share rmse_trips ///
    (sd)   sd_me_share=me_share sd_me_trips=me_trips ///
			sd_mae_share=mae_share ///
           sd_rmse_share=rmse_share ///
           sd_mae_trips=mae_trips ///
           sd_rmse_trips=rmse_trips ///
    (count) n_forecasts=year, ///
    by(model)

merge 1:1 model using `tvd', assert(match) nogen

ds model n_, not
format `r(varlist)' %9.4f



gen species="all"

}
list species model mae_share rmse_share me_share mae_trips rmse_trips me_trips , ///
    sepby(species) noobs abbreviate(16)
*list model mean_mae_share mean_rmse_share mean_mae_trips mean_rmse_trips mean_tvd mean_tripwtd_tvd mean_trip_error, noobs abbreviate(30)



*Assess predictive performance based on cod, haddock, and cod + haddock 
qui{
version 17
clear 
set more off

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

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
              observed_trips_lb observed_trips_ub) ///
    keep(1 3) generate(merge_observed)

tabulate merge_observed

* Stop if any predictions lack corresponding MRIP estimates.
*assert merge_observed==3
drop merge_observed
mvencode observed*, mv(0) override

keep if year>=2020

tempfile validation_base focal_results
save `validation_base', replace

* Build the three focal outcomes
local first=1

foreach focal in cod haddock cod_haddock {

    use `validation_base', clear

    if "`focal'"=="cod" {
        keep if prim1_common=="atlanticcod"
        local focal_label "Atlantic cod"
    }
    else if "`focal'"=="haddock" {
        keep if prim1_common=="haddock"
        local focal_label "Haddock"
    }
    else if "`focal'"=="cod_haddock" {
        keep if inlist(prim1_common, "atlanticcod", "haddock")

        * This sums cod and haddock before calculating the errors.
        collapse ///
            (sum) predicted_share observed_share_boot_mean ///
                  predicted_trips observed_trips_boot_mean, ///
            by(model year month1)

        local focal_label "Cod and haddock"
    }

    gen str20 focal_group="`focal'"
    gen str30 focal_label="`focal_label'"

    * Share errors.
    gen double share_error=predicted_share-observed_share_boot_mean
    gen double abs_share_error=abs(share_error)
    gen double sq_share_error=share_error^2

    * Trip errors.
    gen double trip_error=predicted_trips-observed_trips_boot_mean
    gen double abs_trip_error=abs(trip_error)
    gen double sq_trip_error=trip_error^2

    if `first' {
        save `focal_results', replace
        local first=0
    }
    else {
        append using `focal_results'
        save `focal_results', replace
    }
}

use `focal_results', clear
sort focal_group model year month1

* Calculate monthly accuracy by forecast year
collapse ///
    (mean) mae_share=abs_share_error ///
           mse_share=sq_share_error ///
           me_share=share_error ///
           mae_trips=abs_trip_error ///
           mse_trips=sq_trip_error ///
           me_trips=trip_error ///
    (count) n_months=month1, ///
    by(focal_group focal_label model year)

gen double rmse_share=sqrt(mse_share)
gen double rmse_trips=sqrt(mse_trips)


tempfile focal_accuracy_by_year
save `focal_accuracy_by_year', replace

*Average across forecast years
collapse ///
    (mean) mae_share ///
           rmse_share ///
           me_share ///
           mae_trips ///
           rmse_trips ///
           me_trip ///
    (sd)  sd_me_share=me_share sd_me_trips=me_trips ///
			sd_mae_share=mae_share ///
           sd_rmse_share=rmse_share ///
           sd_mae_trips=mae_trips ///
           sd_rmse_trips=rmse_trips ///
    (count) n_forecasts=year, ///
    by(focal_group focal_label model)

sort focal_group rmse_share

format mae_share rmse_share rmse_share me_share sd_me_share sd_mae_share sd_rmse_share %9.4f

format mae_trips rmse_trips me_trips sd_me_trips sd_mae_trips sd_rmse_trips %15.0fc
}




list focal_label model mae_share rmse_share me_share mae_trips rmse_trips me_trips , ///
    sepby(focal_group) noobs abbreviate(16)

	

	
	
	
	
	
qui{
* Evaluate cod versus haddock allocation separately
use `validation_base', clear
keep if inlist(prim1_common, "atlanticcod", "haddock")

keep model year month1 prim1_common predicted_share observed_share_boot_mean
rename  observed_share_boot_mean observed_share

reshape wide predicted_share observed_share, ///
    i(model year month1) j(prim1_common) string

gen double predicted_cod_conditional = ///
    predicted_shareatlanticcod / ///
    (predicted_shareatlanticcod + predicted_sharehaddock)

gen double observed_cod_conditional = ///
    observed_shareatlanticcod / ///
    (observed_shareatlanticcod + observed_sharehaddock)

gen double conditional_error = ///
    predicted_cod_conditional-observed_cod_conditional

gen double abs_conditional_error=abs(conditional_error)
gen double sq_conditional_error=conditional_error^2

collapse ///
    (mean) mae_cod_conditional=abs_conditional_error ///
           mse_cod_conditional=sq_conditional_error ///
           bias_cod_conditional=conditional_error, ///
    by(model year)

gen double rmse_cod_conditional=sqrt(mse_cod_conditional)

collapse ///
    (mean) mean_mae_cod_conditional=mae_cod_conditional ///
           mean_rmse_cod_conditional=rmse_cod_conditional ///
           mean_bias_cod_conditional=bias_cod_conditional, ///
    by(model)

sort mean_rmse_cod_conditional
}
list, noobs abbreviate(30)
