cd "E:\Lou_projects\new_mrip_data"

global data_cd "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"

clear
tempfile master
save `master', emptyok replace

* Build GoM site lookup table once, outside the loop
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

* Pull directed trips, merge with catch data 
local yrz 2010 2011 2012 2013 2014 2015 2016 2017 2018 2019 ///
          2020 2021 2022 2023 2024 2025
local wavelist 1 2 3 4 5 6

foreach yr of local yrz {
    foreach wave of local wavelist {
		*local yr 2024 
		*local wave 4
        local yw = `yr' * 10 + `wave'

        capture confirm file "trip_`yw'.dta"
        if _rc continue

        capture confirm file "catch_`yw'.dta"
        if _rc continue

        di as text "Processing year-wave `yw'"

        tempfile tl1 cl1

        use "trip_`yw'.dta", clear
        renvarlab, lower
        keep if year == `yr' & wave == `wave'
        count
        if r(N) == 0 continue

        sort year strat_id psu_id id_code
        save `tl1', replace
		
        use "catch_`yw'.dta", clear
        renvarlab, lower
        keep if year == `yr' & wave == `wave'
        count
        if r(N) == 0 continue

        sort year strat_id psu_id id_code
        replace common = subinstr(lower(common), " ", "", .)
        save `cl1', replace

        use `tl1', clear
        merge 1:m year strat_id psu_id id_code using `cl1', keep(1 3)
        
        replace common       = subinstr(lower(common), " ", "", .)
		
        replace prim1_common = subinstr(lower(prim1_common), " ", "", .)
        replace prim2_common = subinstr(lower(prim2_common), " ", "", .)

        drop _merge

        keep if inlist(st, 23, 33, 25)

        count
        if r(N) == 0 continue

		
        tostring wave, gen(w2)
        tostring year, gen(year2)
        gen st2 = string(st, "%02.0f")

        gen state = "MA" if st == 25
        replace state = "ME" if st == 23
        replace state = "NH" if st == 33

        gen mode1 = "sh" if inlist(mode_fx, "1", "2", "3")
        replace mode1 = "pr" if inlist(mode_fx, "7")
        replace mode1 = "fh" if inlist(mode_fx, "4", "5")

        gen date = substr(id_code, 6, 8)
        gen month1 = substr(date, 5, 2)
        gen day1 = substr(date, 7, 2)
        drop if inlist(day1, "9x", "xx")
        destring day1, replace
		
        replace claim = 0 if claim == .
		
        merge m:1 intsite state using `mrip_sites', keep(1 3)
        drop _merge

        gen str3 area_s = "XX"
        replace area_s = "WGOM" if st2 == "33"
        replace area_s = nmfs_stock_area if inlist(st2, "25", "23")

        replace wp_int = 0 if wp_int <= 0

        keep strat_id psu_id id_code  area_s mode1 wp_int year state wave prim1_common prim2_common common
        duplicates drop

        gen date_string = substr(id_code, 6, 8)
        gen month1 = substr(date_string, 5, 2)
        gen day1 = substr(date_string, 7, 2)
        drop if inlist(day1, "9x", "xx")
        destring day1 month1, replace
        drop date_string

        gen date = mdy(month1, day1, year)
        format date %td

        append using `master'
        save `master', replace
    }
}

use `master', clear
save "$data_cd\wts_matrix_trips.dta", replace 





u "$data_cd\wts_matrix_trips.dta", clear 

*Keep strata of interest  
keep if area=="WGOM"
keep if inlist(mode, "pr", "fh")

su wp
di "total trip weight: `r(sum)'"

replace prim1_common="tuna" if inlist(prim1_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")
replace prim2_common="tuna" if inlist(prim2_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")
replace common="tuna" if inlist(common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")

preserve
collapse (sum) wp_int, by(prim1_common)
drop if prim1_common==""
drop if strmatch(prim1_common, "*unidentified*")==1
drop if strmatch(prim1_common, "*atlanticmackerel*")==1 //exlcude primary baitfish

su wp
di "total trip weight after removing missing, unidentified, or baitfish primary targets: `r(sum)'"

gsort -wp
gen rank=_n
egen sum=sum(wp)
gen percent=wp/sum
gen cumul=sum(percent)
sort rank
keep rank prim
tempfile rank
save `rank', replace
restore

merge m:1 prim1 using `rank'
keep if _merge==3 & rank<=15 // top 15 primary targeted species
*collapse (sum) wp_int, by(prim1_common area_s)
*gsort - wp


su wp
di "total trip weight after removing rank 15+ primary targets: `r(sum)'"

*******************************************************
* Weighted substitution matrix:
* rows = primary target
* columns = secondary target and species caught
* weight = wp_int
*******************************************************

* Start from merged trip-catch dataset
* One row per trip-species caught after merging catch data

* choose whether to focus on:
	*a) primary target - secondary target 
	*b) primary target - secondary target/caught
	*c) primary target - caught 
	
local prim1_prim2 = 1
local prim1_prim2caught = 0
local prim1_caught = 0 


* Create trip-level primary-secondary target data
preserve

	replace prim1_common = subinstr(prim1_common, "(", "", .)
	replace prim1_common = subinstr(prim1_common, ")", "", .)
	replace prim2_common = subinstr(prim2_common, "(", "", .)
	replace prim2_common = subinstr(prim2_common, ")", "", .) 	
	replace common = subinstr(common, "(", "", .)
	replace common = subinstr(common, ")", "", .)
	
    * Keep one row per trip
    keep id_code prim1_common prim2_common wp_int
    duplicates drop id_code, force
		
    * Drop missing primary target
    drop if missing(prim1_common)

    * Keep nonmissing secondary targets
    keep if !missing(prim2_common)
	
	drop if strmatch(prim2_common, "*unidentified*")==1
	
	su wp
	di "total trip weight after missing or unidentified secondary targets: `r(sum)'"

    * Weighted count of trips by primary-secondary target
    collapse (sum) wt = wp_int, by(prim1_common prim2_common)

    * Rename secondary target as common column variable
    rename prim2_common linked_species

    gen source = "secondary_target"

    tempfile secondary
    save `secondary', replace

restore



* Create trip-level primary target-caught species data
preserve
	replace prim1_common = subinstr(prim1_common, "(", "", .)
	replace prim1_common = subinstr(prim1_common, ")", "", .)
	replace prim2_common = subinstr(prim2_common, "(", "", .)
	replace prim2_common = subinstr(prim2_common, ")", "", .) 	
	replace common = subinstr(common, "(", "", .)
	replace common = subinstr(common, ")", "", .)
	
    * Keep species caught records
    keep id_code prim1_common common wp_int

    drop if missing(prim1_common)
    drop if missing(common)
	drop if strmatch(common, "*unidentified*")==1

	drop if prim1==common
	
    * Weighted count of trips catching species, by primary target
    collapse (sum) wt = wp_int, by(prim1_common common)

    rename common linked_species

    gen source = "caught_species"

    tempfile caught
    save `caught', replace

restore


* Combine primary target with secondary-target and/or caught-species links as needed 

if (`prim1_prim2'==1){
use `secondary', clear
}

if (`prim1_prim2caught'==1){
use `secondary', clear
append using `caught'

}

if (`prim1_caught'==1){
use `caught', clear
}

collapse (sum) wt, by(prim1_common linked_species)

* Convert to row shares:
* P(linked species | primary target)

bysort prim1_common: egen row_total = total(wt)
gen share = wt / row_total

* Reshape wide to make substitution matrix

* Clean linked_species names so they can become variable names
gen linked_clean = lower(linked_species)

keep prim1_common linked_clean share wt
drop if prim1_common==linked_clean

* If primary target has more than one linked species, drop linked species above the 95th percentile of share. 
* This focuses the analysis on the most common primary-secondary species combinations
gsort prim1_common -share
bysort prim1: gen cumul_chare=sum(share)
bysort prim1: gen tab=_n
drop if cumul>.95 & tab>1

drop share cumul
bysort prim1: egen sum=sum(wt)
gen share=wt/sum
drop sum

su wt
di "final total trip weight : `r(sum)'"

save "$data_cd\wts_matrix_trips_shares.dta", replace 

