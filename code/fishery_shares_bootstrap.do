*===============================================================================
* MRIP OBSERVED FISHERY SHARES WITH SAMPLING UNCERTAINTY
*===============================================================================

version 17
clear all
set more off

global input_dir  "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

set seed 03211990


local n_reps 500

*-------------------------------------------------------------------------------
* 1. PREPARE MRIP TRIP DATA
*-------------------------------------------------------------------------------

*===============================================================================
* 1. PREPARE FULL MRIP SAMPLE
*===============================================================================

use "$input_dir\trip_data.dta", clear
rename mode1 mode

* Define the analytical subpopulation, but do not drop other observations yet.
gen byte in_sample = ///
    (inlist(prim1_common, "atlanticcod", "blackseabass", "bluefish", "blueshark", "haddock", "littletunny") | ///
     inlist(prim1_common, "pollock", "acadianredfish", "scup", "shortfinmako", "stripedbass") | ///
     inlist(prim1_common, "summerflounder", "tautog", "tuna", "winterflounder")) & ///
    inlist(mode, "pr", "fh") & area_s=="WGOM"

keep if inrange(year, 2010, 2025)
drop if missing(year, wp_int, strat_id, psu_id)

* Use the actual MRIP stratum identifier.
* Cross with year only in case strat_id values are recycled between years.
*
* Do not add month1 unless month1 is genuinely a separate component of the
* survey design that is not already represented by strat_id.
egen long boot_stratum = group(year  strat_id), label
egen long boot_psu = group(year strat_id psu_id), label

* Count distinct PSUs within each stratum using the full survey sample.
bysort boot_stratum boot_psu: gen byte tag_psu = _n==1
bysort boot_stratum: egen int n_psu_stratum = total(tag_psu)
drop tag_psu

tabulate n_psu_stratum

* Show the actual singleton strata.
preserve
    keep if n_psu_stratum==1
    keep year month1 strat_id boot_stratum boot_psu
    duplicates drop
    sort year month1 boot_stratum
    list, sepby(year month1) noobs
restore

svyset boot_psu [pweight=wp_int], ///
    strata(boot_stratum) singleunit(certainty)

compress

tempfile analysis_data bootstrap_multi bootstrap_singleton
tempfile cell_template point_estimates bootstrap_draws

save `analysis_data', replace


* Multiple-PSU strata: these will be resampled.
preserve
    keep if n_psu_stratum > 1
    save `bootstrap_multi', replace
restore

* Singleton strata: these remain unchanged in every replicate.
preserve
    keep if n_psu_stratum == 1
    save `bootstrap_singleton', replace
restore

*-------------------------------------------------------------------------------
* 2. CREATE COMPLETE YEAR × FISHERY TEMPLATE
*
* This restores zero-trip cells if a fishery disappears from a bootstrap sample.
*-------------------------------------------------------------------------------

preserve

    keep if in_sample
    drop if missing(prim1_common, month1)

    keep year month1 prim1_common
    duplicates drop
    sort year month1 prim1_common

    save `cell_template', replace

restore


*-------------------------------------------------------------------------------
* 3. ORIGINAL MRIP POINT ESTIMATES
*-------------------------------------------------------------------------------

preserve

    keep if in_sample
    drop if missing(prim1_common, month1)

    collapse (sum) observed_trips_point=wp_int, ///
        by(year month1 prim1_common)

    bysort year month1: egen double all_trips_point = ///
        total(observed_trips_point)

    gen double observed_share_point = ///
        observed_trips_point/all_trips_point

    assert inrange(observed_share_point, 0, 1)

    bysort year month1: egen double share_check = ///
        total(observed_share_point)

    assert abs(share_check - 1) < 1e-10
    drop share_check

    sort year month1 prim1_common
    save `point_estimates', replace

restore

/*
*===============================================================================
* 4. STRATIFIED PSU BOOTSTRAP
*===============================================================================

tempname post_boot

postfile `post_boot' ///
    int    replicate ///
    int    bootstrap_attempt ///
    int    year ///
    int    month1 ///
    str32  prim1_common ///
    double observed_trips ///
    double observed_share ///
    using `bootstrap_draws', replace


local accepted = 0
local attempted = 0
local rejected = 0
local max_attempts = 10*`n_reps'

while `accepted' < `n_reps' & `attempted' < `max_attempts' {

    local ++attempted

    * Resample strata containing at least two PSUs.
    use `bootstrap_multi', clear
    bsample, cluster(boot_psu) strata(boot_stratum)

    * Add certainty/singleton strata unchanged.
    * nolabel suppresses harmless duplicate value-label messages.
    append using `bootstrap_singleton', nolabel

    * Apply the analytical subpopulation after resampling.
    keep if in_sample
    drop if missing(prim1_common, month1)

    collapse (sum) observed_trips=wp_int, ///
        by(year month1 prim1_common)

    * Restore year × month × fishery cells absent from the replicate.
    merge 1:1 year month1 prim1_common using `cell_template', nogen
    replace observed_trips = 0 if missing(observed_trips)

    bysort year month1: egen double all_trips = ///
        total(observed_trips)

    * Reject the draw if any year-month has no eligible trips.
    quietly count if all_trips<=0 | missing(all_trips)

    if r(N)>0 {

        local ++rejected

        if `rejected'<=10 | mod(`rejected', 25)==0 {
            display as text ///
                "Rejected attempt `attempted': zero denominator in at least one year-month"
        }

        continue
    }

    * This is now a valid replicate.
    local ++accepted

    gen double observed_share = observed_trips/all_trips

    assert inrange(observed_share, 0, 1)

    bysort year month1: egen double share_check = ///
        total(observed_share)

    assert abs(share_check - 1) < 1e-10
    drop share_check all_trips

    sort year month1 prim1_common

    quietly count
    local n = r(N)

    forvalues i = 1/`n' {
        post `post_boot' ///
            (`accepted') ///
            (`attempted') ///
            (year[`i']) ///
            (month1[`i']) ///
            (prim1_common[`i']) ///
            (observed_trips[`i']) ///
            (observed_share[`i'])
    }

    if mod(`accepted', 25)==0 {
        display as result ///
            "Accepted `accepted' of `n_reps' replicates; `rejected' attempts rejected"
    }
}

postclose `post_boot'


* Confirm that the requested number of valid replicates was obtained.
if `accepted' < `n_reps' {
    display as error ///
        "Only `accepted' valid replicates obtained after `attempted' attempts."
    exit 498
}

display as result ///
    "Completed `accepted' valid replicates from `attempted' attempts."

display as result ///
    "Rejected replicates: `rejected' (" ///
    %5.1f 100*`rejected'/`attempted' "%)"
*-------------------------------------------------------------------------------
* 5. SAVE REPLICATE-LEVEL OBSERVED SHARES
*-------------------------------------------------------------------------------

use `bootstrap_draws', clear

label variable replicate          "Accepted MRIP bootstrap replicate"
label variable bootstrap_attempt  "Original bootstrap sampling attempt"
label variable observed_trips     "Bootstrap MRIP trip estimate"
label variable observed_share     "Bootstrap MRIP fishery share"

sort replicate year month1 prim1_common
compress

save "$output_dir\mrip_observed_share_bootstrap_draws.dta", replace
*/

*-------------------------------------------------------------------------------
* 6. SUMMARIZE BOOTSTRAP DISTRIBUTIONS
*-------------------------------------------------------------------------------

use "$output_dir\mrip_observed_share_bootstrap_draws.dta", clear

* Marginal percentile confidence intervals.
bysort year month1 prim1_common: egen double observed_share_lb = ///
    pctile(observed_share), p(2.5)

bysort year month1 prim1_common: egen double observed_share_ub = ///
    pctile(observed_share), p(97.5)

bysort year month1 prim1_common: egen double observed_trips_lb = ///
    pctile(observed_trips), p(2.5)

bysort year month1 prim1_common: egen double observed_trips_ub = ///
    pctile(observed_trips), p(97.5)

collapse ///
    (mean) observed_share_boot_mean=observed_share ///
           observed_trips_boot_mean=observed_trips ///
    (sd)   observed_share_se=observed_share ///
           observed_trips_se=observed_trips ///
    (firstnm) observed_share_lb observed_share_ub ///
              observed_trips_lb observed_trips_ub, ///
    by(year month1 prim1_common)
sort prim1_common year month1
merge 1:1 year month1 prim1_common using `point_estimates', assert(match) nogen

order year  month1 prim1_common ///
    observed_trips_point observed_trips_se ///
    observed_trips_lb observed_trips_ub ///
    observed_share_point observed_share_se ///
    observed_share_lb observed_share_ub ///
    observed_trips_boot_mean observed_share_boot_mean
	
format observed_trips* %15.0fc 
format observed_share* %9.4f 
sort year month1 prim1_common 
compress 
save "$output_dir\mrip_observed_share_uncertainty.dta", replace
*===============================================================================
* PLOT MONTHLY MRIP BOOTSTRAP SHARE DISTRIBUTIONS
*===============================================================================
use "$output_dir\mrip_observed_share_uncertainty.dta", clear

use "$output_dir\mrip_observed_share_bootstrap_draws.dta", clear

* Select species and years to display.
keep if inlist(prim1_common, "atlanticcod", "haddock", "stripedbass")
keep if inlist(year, 2024)

* Add the point estimates and confidence intervals.
merge m:1 year month1 prim1_common using ///
    "$output_dir\mrip_observed_share_uncertainty.dta", ///
    keepusing(observed_share_point observed_share_boot_mean ///
              observed_share_lb observed_share_ub) ///
    keep(match) nogen

* Labels for the graph panels.
gen str20 species_label = ""
replace species_label = "Atlantic cod" if prim1_common=="atlanticcod"
replace species_label = "Haddock"       if prim1_common=="haddock"
replace species_label = "Striped bass"  if prim1_common=="stripedbass"

* Give each year a label suitable for the panels.
gen str12 panel_year = string(year)

* Random horizontal jitter lets overlapping replicate values remain visible.
set seed 03211990
gen double month_jitter = month1 + (runiform() - 0.5)*0.32

* Tag one record per year × month × species for summary markers.
egen byte cell_tag = tag(year month1 prim1_common)

format observed_share observed_share_point ///
    observed_share_boot_mean observed_share_lb observed_share_ub %6.3f

format observed_trips* %15.0fc
format observed_share* %9.4f

sort year prim1_common
compress

save "$output_dir\mrip_observed_share_uncertainty.dta", replace

label define month_lbl ///
    1 "Jan" 2 "Feb" 3 "Mar" 4 "Apr" ///
    5 "May" 6 "Jun" 7 "Jul" 8 "Aug" ///
    9 "Sep" 10 "Oct" 11 "Nov" 12 "Dec", replace

label values month1 month_lbl

	
	
twoway ///
    (scatter observed_share month_jitter, ///
        mcolor(gs8%15) ///
        msize(tiny) ///
        msymbol(O)) ///
    (scatter observed_share_boot_mean month1 if cell_tag, ///
        mcolor(navy) ///
        msize(vsmall)) ///
		(rcap observed_share_lb observed_share_ub month1 if cell_tag, ///
        lcolor(navy%65) ///
        lwidth(medthick)), ///
    by(species_label panel_year, legend( ///
        order(1 "Bootstrap replicates" ///
              2 "Bootstrap mean" ) ///
        rows(1) ///
        position(6) ///
        size(small)) ///
        cols(3) ///
        note("") ///
        compact) ///
    xlabel(1(1)12, ///
        valuelabel ///
        labsize(small) ///
        angle(45)) ///
    xtitle("Month") ///
    ytitle("Observed fishery share") ///
    ylabel(, angle(horizontal) format(%4.2f)) ///
    graphregion(color(white)) ///
    plotregion(color(white)) ///
    name(mrip_bootstrap_shares, replace)

graph export ///
    "$output_dir\mrip_bootstrap_shares_selected_species.png", ///
    width(3200) replace