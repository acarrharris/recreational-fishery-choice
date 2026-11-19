version 17
clear
set more off

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

*===============================================================================
* 1. PREPARE MONTHLY PREDICTIONS AND OBSERVATIONS
*===============================================================================

use "$output_dir\rolling_validation_monthly.dta", clear

rename cal_month month1
rename alt_name prim1_common
rename forecast_year year

keep year model prim1_common month1 predicted_share predicted_trips
keep if year>=2016

merge m:1 year month1 prim1_common using ///
    "$output_dir\mrip_observed_share_uncertainty.dta"	, ///
    keepusing(observed_share_boot_mean observed_trips_boot_mean) ///
    keep(1 3) generate(merge_observed)

tabulate merge_observed

* Unmatched prediction cells represent zero observed MRIP trips.
replace observed_share_boot_mean=0 if merge_observed==1
replace observed_trips_boot_mean=0 if merge_observed==1
drop merge_observed

isid model year month1 prim1_common

* Store the evaluation-period endpoints.
quietly summarize year, meanonly
local first_year=r(min)
local last_year=r(max)

* Confirm that predicted shares sum to one within each model-year-month.
bysort model year month1: egen double predicted_share_sum=total(predicted_share)
assert abs(predicted_share_sum-1)<1e-6
drop predicted_share_sum

* Inspect the corresponding observed-share totals.
bysort model year month1: egen double observed_share_sum=total(observed_share_boot_mean)
summarize observed_share_sum, detail
drop observed_share_sum

tempfile validation_base
save `validation_base', replace

*===============================================================================
* 2. BUILD FOUR ANALYSIS GROUPS
*
*    all          = all 15 alternatives evaluated separately
*    cod          = Atlantic cod
*    haddock      = haddock
*    cod_haddock  = cod and haddock combined before errors are calculated
*===============================================================================

* All 15 alternatives.
use `validation_base', clear
gen str20 analysis_group="all"
gen str30 analysis_label="All species"

keep analysis_group analysis_label model year month1 prim1_common ///
    predicted_share observed_share_boot_mean ///
    predicted_trips observed_trips_boot_mean

tempfile all_cells
save `all_cells', replace

* Atlantic cod.
use `validation_base', clear
keep if prim1_common=="atlanticcod"

gen str20 analysis_group="cod"
gen str30 analysis_label="Atlantic cod"

keep analysis_group analysis_label model year month1 prim1_common ///
    predicted_share observed_share_boot_mean ///
    predicted_trips observed_trips_boot_mean

tempfile cod_cells
save `cod_cells', replace

* Haddock.
use `validation_base', clear
keep if prim1_common=="haddock"

gen str20 analysis_group="haddock"
gen str30 analysis_label="Haddock"

keep analysis_group analysis_label model year month1 prim1_common ///
    predicted_share observed_share_boot_mean ///
    predicted_trips observed_trips_boot_mean

tempfile haddock_cells
save `haddock_cells', replace

* Cod and haddock combined.
use `validation_base', clear
keep if inlist(prim1_common, "atlanticcod", "haddock")

collapse ///
    (sum) predicted_share observed_share_boot_mean ///
          predicted_trips observed_trips_boot_mean, ///
    by(model year month1)

gen str20 analysis_group="cod_haddock"
gen str30 analysis_label="Cod and haddock"
gen str20 prim1_common="cod_haddock"

keep analysis_group analysis_label model year month1 prim1_common ///
    predicted_share observed_share_boot_mean ///
    predicted_trips observed_trips_boot_mean

tempfile cod_haddock_cells
save `cod_haddock_cells', replace

* Combine all four analysis groups.
use `all_cells', clear
append using `cod_cells'
append using `haddock_cells'
append using `cod_haddock_cells'

isid analysis_group model year month1 prim1_common

*===============================================================================
* 3. CALCULATE CELL-LEVEL ERRORS
*===============================================================================

gen double share_error=predicted_share-observed_share_boot_mean
gen double abs_share_error=abs(share_error)
gen double sq_share_error=share_error^2

gen double trip_error=predicted_trips-observed_trips_boot_mean
gen double abs_trip_error=abs(trip_error)
gen double sq_trip_error=trip_error^2

tempfile analysis_cells
save `analysis_cells', replace

*===============================================================================
* 4. ME, MAE, AND RMSE BY FORECAST YEAR
*===============================================================================

collapse ///
    (mean) me_share=share_error ///
           mae_share=abs_share_error ///
           mse_share=sq_share_error ///
           me_trips=trip_error ///
           mae_trips=abs_trip_error ///
           mse_trips=sq_trip_error ///
    (count) n_cells=abs_share_error, ///
    by(analysis_group analysis_label model year)

gen double rmse_share=sqrt(mse_share)
gen double rmse_trips=sqrt(mse_trips)

drop mse_share mse_trips

tempfile accuracy_by_year
save `accuracy_by_year', replace

*===============================================================================
* 5. UNWEIGHTED TVD BY FORECAST YEAR
*===============================================================================

use `analysis_cells', clear

collapse ///
    (sum) sum_abs_share_error=abs_share_error ///
          sum_abs_trip_error=abs_trip_error, ///
    by(analysis_group analysis_label model year month1)

* For the full choice distribution:
*     TVD = 0.5 times the sum of absolute share errors.
*
* For a focal category versus all other alternatives:
*     TVD = the absolute focal-share error.
gen double monthly_tvd_share=cond( ///
    analysis_group=="all", ///
    0.5*sum_abs_share_error, ///
    sum_abs_share_error ///
)

label variable monthly_tvd_share ///
    "Monthly TVD: full distribution or focal category versus rest"

* This is not technically a TVD because raw predicted and observed
* monthly trip totals can differ. Retain it only for all species.
gen double monthly_half_l1_trip_error=0.5*sum_abs_trip_error ///
    if analysis_group=="all"

* Give each forecast month equal weight.
collapse ///
    (mean) tvd_share=monthly_tvd_share ///
           half_l1_trip_error=monthly_half_l1_trip_error ///
    (count) n_months=month1, ///
    by(analysis_group analysis_label model year)

tempfile tvd_by_year
save `tvd_by_year', replace


*===============================================================================
* 6. COMBINE ACCURACY AND TVD RESULTS BY YEAR
*===============================================================================

use `accuracy_by_year', clear

merge 1:1 analysis_group model year using `tvd_by_year', ///
    assert(match) nogen

sort analysis_group model year

tempfile results_by_year
save `results_by_year', replace

*===============================================================================
* 7. AVERAGE RESULTS ACROSS ALL FORECAST YEARS
*===============================================================================

collapse ///
    (mean) me_share mae_share rmse_share ///
           me_trips mae_trips rmse_trips ///
           tvd_share half_l1_trip_error ///
           mean_n_cells=n_cells mean_n_months=n_months ///
    (sd)   sd_me_share=me_share ///
           sd_mae_share=mae_share ///
           sd_rmse_share=rmse_share ///
           sd_me_trips=me_trips ///
           sd_mae_trips=mae_trips ///
           sd_rmse_trips=rmse_trips ///
           sd_tvd_share=tvd_share ///
           sd_half_l1_trip_error=half_l1_trip_error ///
    (count) n_forecasts=year, ///
    by(analysis_group analysis_label model)

gen int year=.
gen str12 evaluation_period="`first_year'-`last_year'"
gen str10 result_level="combined"

tempfile results_combined
save `results_combined', replace

*===============================================================================
* 8. APPEND INDIVIDUAL-YEAR AND COMBINED RESULTS
*===============================================================================

use `results_by_year', clear

gen str12 evaluation_period=string(year)
gen str10 result_level="year"
gen int n_forecasts=1

* These SDs are defined only for the combined, across-year results.
foreach v in me_share mae_share rmse_share ///
    me_trips mae_trips rmse_trips ///
    tvd_share half_l1_trip_error {

    gen double sd_`v'=.
}

rename n_cells mean_n_cells
rename n_months mean_n_months

append using `results_combined'

order result_level evaluation_period year ///
    analysis_group analysis_label model ///
    me_share mae_share rmse_share ///
    me_trips mae_trips rmse_trips ///
    tvd_share half_l1_trip_error ///
    n_forecasts mean_n_months mean_n_cells

sort analysis_group model result_level year

*===============================================================================
* 9. FORMAT, SAVE, AND DISPLAY
*===============================================================================

format me_share mae_share rmse_share ///
       tvd_share ///
       sd_me_share sd_mae_share sd_rmse_share ///
       sd_tvd_share %9.4f

format me_trips mae_trips rmse_trips half_l1_trip_error ///
       sd_me_trips sd_mae_trips sd_rmse_trips ///
       sd_half_l1_trip_error %15.0fc

compress

export delimited using "$output_dir\rolling_prediction_accuracy_combined.csv", replace

list evaluation_period analysis_label model ///
    me_share mae_share rmse_share ///
    me_trips mae_trips rmse_trips ///
    tvd_share ///
    if result_level=="combined", ///
    sepby(analysis_group) noobs abbreviate(20)
list evaluation_period analysis_label model ///
    mae_share rmse_share me_share tvd_share ///
    if result_level=="year", ///
    sepby(analysis_group year) noobs abbreviate(20)