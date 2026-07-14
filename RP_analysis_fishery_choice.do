

cd "C:\Users\andrew.carr-harris\Desktop\MRIP_data"

clear
tempfile master
save `master', emptyok replace

* Build site lookup once, outside the loop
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
		*/
        replace prim1_common = subinstr(lower(prim1_common), " ", "", .)
        replace prim2_common = subinstr(lower(prim2_common), " ", "", .)

        *drop _merge

        keep if inlist(st, 23, 33, 25)

        count
        if r(N) == 0 continue

		* classify trips
        gen str1 dom_id = "5"

		* 1. Target cod only
		replace dom_id = "1" if ///
			prim1_common == "atlanticcod" & ///
			!inlist(prim2_common, "haddock", "pollock")
		
		* 2. Target haddock only
		replace dom_id = "2" if ///
			prim1_common == "haddock" & ///
			!inlist(prim2_common, "atlanticcod", "pollock")

		* 3. Target pollock only
		replace dom_id = "3" if ///
			prim1_common == "pollock" & ///
			!inlist(prim2_common, "atlanticcod", "haddock")

		* 4. Mixed groundfish target
		replace dom_id = "4" if ///
			inlist(prim1_common, "atlanticcod", "haddock", "pollock") & ///
			inlist(prim2_common, "atlanticcod", "haddock", "pollock") & ///
			prim1_common != prim2_common

		/*
		* 6. Caught cod/haddock/pollock but did not target them
		replace dom_id = "6" if ///
			inlist(common, "atlanticcod", "haddock", "pollock") & ///
			!inlist(prim1_common, "atlanticcod", "haddock", "pollock") & ///
			!inlist(prim2_common, "atlanticcod", "haddock", "pollock")
		*/
		
		destring dom_id, gen(trip_type)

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
		
		/*
        replace claim = 0 if claim == .

        gen domain_claim = claim if inlist(common, "atlanticcod", "haddock")
        mvencode domain_claim, mv(0) override

        bysort strat_id psu_id leader (dom_id): gen gc_flag = dom_id[1]
        bysort strat_id psu_id leader (domain_claim): gen claim_flag = domain_claim[_N]

        replace dom_id = "1" if strmatch(dom_id, "5") & claim_flag > 0 & claim_flag != . & strmatch(gc_flag, "1")
        replace dom_id = "2" if strmatch(dom_id, "5") & claim_flag > 0 & claim_flag != . & strmatch(gc_flag, "2")
        replace dom_id = "3" if strmatch(dom_id, "5") & claim_flag > 0 & claim_flag != . & strmatch(gc_flag, "3")
        replace dom_id = "4" if strmatch(dom_id, "5") & claim_flag > 0 & claim_flag != . & strmatch(gc_flag, "4")
        replace dom_id = "6" if strmatch(dom_id, "5") & claim_flag > 0 & claim_flag != . & strmatch(gc_flag, "6")
		*/
        merge m:1 intsite state using `mrip_sites', keep(1 3)
        drop _merge

        gen str3 area_s = "XX"
        replace area_s = "WGOM" if st2 == "33"
        replace area_s = nmfs_stock_area if inlist(st2, "25", "23")

        bysort year wave strat_id psu_id id_code (dom_id): gen count_obs1 = _n
        keep if count_obs1 == 1

        replace wp_int = 0 if wp_int <= 0

        keep strat_id psu_id id_code dom_id area_s mode1 wp_int year state wave prim1_common prim2_common
        duplicates drop

        gen date_string = substr(id_code, 6, 8)
        gen month1 = substr(date_string, 5, 2)
        gen day1 = substr(date_string, 7, 2)
        drop if inlist(day1, "9x", "xx")
        destring day1 month1, replace
        drop date_string

        gen date = mdy(month1, day1, year)
        format date %td

        gen trip_type1 = "cod_trip" if dom_id == "1" & area_s == "WGOM"
        replace trip_type1 = "other" if trip_type1 != "cod_trip"

        gen trip_type2 = "hadd_trip" if dom_id == "2" & area_s == "WGOM"
        replace trip_type2 = "other" if trip_type2 != "hadd_trip"

        gen trip_type3 = "poll_trip" if dom_id == "3" & area_s == "WGOM"
        replace trip_type3 = "other" if trip_type3 != "poll_trip"
		
		 gen trip_type4 = "multi_trip" if dom_id == "4" & area_s == "WGOM"
        replace trip_type4 = "other" if trip_type4 != "multi_trip"
		/*
		gen trip_type6 = "catchonly_trip" if dom_id == "6" & area_s == "WGOM"
        replace trip_type6 = "other" if trip_type6 != "catchonly_trip"
		*/
        append using `master'
        save `master', replace
    }
}

use `master', clear

save "C:\Users\andrew.carr-harris\Desktop\MRIP_data\historical_trips_cod_hadd.dta", replace 

u "C:\Users\andrew.carr-harris\Desktop\MRIP_data\historical_trips_cod_hadd.dta", clear  

drop if mode=="sh"
keep if date>=td(01may2010)

tempfile trips
save `trips', replace 

* Create time series of cod fishing regulations
clear 
local start_date = date("2010-05-01", "YMD")
local end_date = date("2026-04-30", "YMD")

* Create a new dataset with one row per day
local obs = `end_date' - `start_date' + 1
set obs `obs'
generate date = `start_date' + _n - 1
format date %td

* Create variables for regulations
generate season_open = 0
generate for_hire_boat_size_limit = .
generate private_boat_size_limit = .
generate for_hire_boat_bag_limit = .
generate private_boat_bag_limit = .

* Macro to replace values for a specific date range
capture program drop replace_regs
program replace_regs
    syntax, start(string) end(string) ///
            for_hire_size(real) private_size(real) ///
            [for_hire_bag(string) private_bag(string)]
    
    * Convert dates
    local start_date = date("`start'", "YMD")
    local end_date = date("`end'", "YMD")
    
    * Replace season open
    replace season_open = 1 if inrange(date, `start_date', `end_date')
    
    * Replace size limits
    replace for_hire_boat_size_limit = `for_hire_size' if inrange(date, `start_date', `end_date')
    replace private_boat_size_limit = `private_size' if inrange(date, `start_date', `end_date')
    
    * Replace bag limits (handling 'no limit' case)
    if "`for_hire_bag'" != "" & "`for_hire_bag'" != "no limit" {
        replace for_hire_boat_bag_limit = `for_hire_bag' if inrange(date, `start_date', `end_date')
    }
    else if "`for_hire_bag'" == "no limit" {
        replace for_hire_boat_bag_limit = . if inrange(date, `start_date', `end_date')
    }
    
    if "`private_bag'" != "" & "`private_bag'" != "no limit" {
        replace private_boat_bag_limit = `private_bag' if inrange(date, `start_date', `end_date')
    }
    else if "`private_bag'" == "no limit" {
        replace private_boat_bag_limit = . if inrange(date, `start_date', `end_date')
    }
end

* Apply regulations for each period
* 2010
replace_regs, start(2010-05-01) end(2010-10-31) for_hire_size(24) private_size(24) ///
    for_hire_bag(10) private_bag(10)
	
* 2011 period 1
replace_regs, start(2011-04-16) end(2011-04-30) for_hire_size(24) private_size(24) ///
    for_hire_bag(10) private_bag(10)

* 2011 period 2
replace_regs, start(2011-05-01) end(2011-10-31) for_hire_size(24) private_size(24) ///
    for_hire_bag(10) private_bag(10)

* 2012 period 1
replace_regs, start(2012-04-16) end(2012-04-30) for_hire_size(24) private_size(24) ///
    for_hire_bag(10) private_bag(10)

* Continue with similar detailed logic for subsequent years
* 2012 period 2
replace_regs, start(2012-05-01) end(2012-10-31) for_hire_size(19) private_size(19) ///
    for_hire_bag(9) private_bag(9)

* 2013 period 1
replace_regs, start(2013-04-16) end(2013-04-30) for_hire_size(19) private_size(19) ///
    for_hire_bag(9) private_bag(9)

* 2013 period 2
replace_regs, start(2013-05-01) end(2013-10-31) for_hire_size(19) private_size(19) ///
    for_hire_bag(9) private_bag(9)

* 2014 period 1
replace_regs, start(2014-04-16) end(2014-04-30) for_hire_size(19) private_size(19) ///
    for_hire_bag(9) private_bag(9)	
	
* 2014 period 2
replace_regs, start(2014-05-01) end(2014-08-31) for_hire_size(21) private_size(21) ///
    for_hire_bag(9) private_bag(9)
	
/* 2015 period 1
replace_regs, start(2014-04-16) end(2014-04-30) for_hire_size(19) private_size(19) ///
    for_hire_bag(9) private_bag(9)	
		**need to add different regs by state below
*/
	
* 2016 
replace_regs, start(2016-08-01) end(2016-09-30) for_hire_size(24) private_size(24) ///
    for_hire_bag(1) private_bag(1)	

* 2017 
replace_regs, start(2017-08-01) end(2017-09-30) for_hire_size(24) private_size(24) ///
    for_hire_bag(1) private_bag(1)		

*2018 closed 

* 2019	
replace_regs, start(2019-09-15) end(2019-09-30) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(1)		

* 2020 
replace_regs, start(2020-09-08) end(2020-09-14) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(0)
	
replace_regs, start(2020-09-15) end(2020-09-30) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(1)	

replace_regs, start(2020-10-01) end(2020-10-07) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(0)	
	
* 2021
replace_regs, start(2021-04-01) end(2021-04-14) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(1)	
	
replace_regs, start(2021-09-08) end(2021-09-14) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(0)
	
replace_regs, start(2021-09-15) end(2021-09-30) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(1)	

replace_regs, start(2021-10-01) end(2021-10-07) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(0)		

*2022 
replace_regs, start(2022-04-01) end(2022-04-14) for_hire_size(21) private_size(21) ///
    for_hire_bag(1) private_bag(1)

replace_regs, start(2022-09-22) end(2022-10-07) for_hire_size(22) private_size(22) ///
    for_hire_bag(1) private_bag(1)
	
*2023 
replace_regs, start(2023-04-01) end(2023-04-23) for_hire_size(22) private_size(22) ///
    for_hire_bag(1) private_bag(1)
	
replace_regs, start(2023-09-01) end(2023-10-31) for_hire_size(22) private_size(22) ///
    for_hire_bag(1) private_bag(1)	
	
*2024 
replace_regs, start(2024-09-01) end(2024-10-31) for_hire_size(23) private_size(23) ///
    for_hire_bag(1) private_bag(1)	
	
*2025 
replace_regs, start(2025-09-01) end(2025-10-31) for_hire_size(23) private_size(23) ///
    for_hire_bag(1) private_bag(1)	
		
	
* Label variables for clarity
label variable date "Calendar Date"
label variable season_open "Fishing Season Open (1=Yes, 0=No)"
label variable for_hire_boat_size_limit "For-hire Boat Size Limit (inches)"
label variable private_boat_size_limit "Private Boat Size Limit (inches)"
label variable for_hire_boat_bag_limit "For-hire Boat Bag Limit"
label variable private_boat_bag_limit "Private Boat Bag Limit"

* additional cod regulations - coded below 
* 2015 cod closed, but I adjust to allow harvest due to state regs as per Scott: "2015 was the first closure year and it took time for the states to get on board. The fishery was closed in federal waters, but the states of ME, NH, and MA allowed harvest as long as it occurred in state waters. MA had a bag=1, min size = 19" that year. Thus, MA anglers generally just followed the state regs no matter where they caught the fish because enforcement generally occurs on shore. ME did close their state fishery as well in 2015, but not until Aug. 8 that year. NH was the big culprit where they kept the 9 fish bag limit that year."

sort date
renvarlab for_hire_boat_size_limit private_boat_size_limit for_hire_boat_bag_limit private_boat_bag_limit season_open, prefix(cod_)

tempfile codregs
save `codregs', replace 

* Create time series of haddock fishing regulations
clear all
local start_date = date("2010-05-01", "YMD")
local end_date = date("2026-04-30", "YMD")

* Create a new dataset with one row per day
local obs = `end_date' - `start_date' + 1
set obs `obs'
generate date = `start_date' + _n - 1
format date %td

* Create variables for regulations
generate season_open = 0
generate for_hire_boat_size_limit = .
generate private_boat_size_limit = .
generate for_hire_boat_bag_limit = .
generate private_boat_bag_limit = .

* Macro to replace values for a specific date range
capture program drop replace_regs
program replace_regs
    syntax, start(string) end(string) ///
            for_hire_size(real) private_size(real) ///
            [for_hire_bag(string) private_bag(string)]
    
    * Convert dates
    local start_date = date("`start'", "YMD")
    local end_date = date("`end'", "YMD")
    
    * Replace season open
    replace season_open = 1 if inrange(date, `start_date', `end_date')
    
    * Replace size limits
    replace for_hire_boat_size_limit = `for_hire_size' if inrange(date, `start_date', `end_date')
    replace private_boat_size_limit = `private_size' if inrange(date, `start_date', `end_date')
    
    * Replace bag limits (handling 'no limit' case)
    if "`for_hire_bag'" != "" & "`for_hire_bag'" != "no limit" {
        replace for_hire_boat_bag_limit = `for_hire_bag' if inrange(date, `start_date', `end_date')
    }
    else if "`for_hire_bag'" == "no limit" {
        replace for_hire_boat_bag_limit = . if inrange(date, `start_date', `end_date')
    }
    
    if "`private_bag'" != "" & "`private_bag'" != "no limit" {
        replace private_boat_bag_limit = `private_bag' if inrange(date, `start_date', `end_date')
    }
    else if "`private_bag'" == "no limit" {
        replace private_boat_bag_limit = . if inrange(date, `start_date', `end_date')
    }
end

* Apply regulations for each period
* 2010-2011
replace_regs, start(2010-05-01) end(2011-04-30) for_hire_size(18) private_size(18) ///
    for_hire_bag("no limit") private_bag("no limit")

* 2011 period 1
replace_regs, start(2011-05-01) end(2012-01-05) for_hire_size(18) private_size(18) ///
    for_hire_bag("no limit") private_bag("no limit")

* 2011 period 2
replace_regs, start(2012-01-06) end(2012-04-19) for_hire_size(19) private_size(19) ///
    for_hire_bag(9) private_bag(9)

* 2011 period 3
replace_regs, start(2012-04-20) end(2012-04-30) for_hire_size(18) private_size(18) ///
    for_hire_bag("no limit") private_bag("no limit")

* Continue with similar detailed logic for subsequent years
* 2012
replace_regs, start(2012-05-01) end(2013-04-30) for_hire_size(18) private_size(18) ///
    for_hire_bag("no limit") private_bag("no limit")

* 2013
replace_regs, start(2013-05-01) end(2014-04-30) for_hire_size(21) private_size(21) ///
    for_hire_bag("no limit") private_bag("no limit")

* 2014
replace_regs, start(2014-05-01) end(2014-08-31) for_hire_size(21) private_size(21) ///
    for_hire_bag(3) private_bag(3)
replace_regs, start(2014-11-01) end(2015-02-28) for_hire_size(21) private_size(21) ///
    for_hire_bag(3) private_bag(3)

* 2015
replace_regs, start(2015-05-01) end(2015-08-31) for_hire_size(17) private_size(17) ///
    for_hire_bag(3) private_bag(3)
replace_regs, start(2015-11-01) end(2016-02-29) for_hire_size(17) private_size(17) ///
    for_hire_bag(3) private_bag(3)

* 2016
replace_regs, start(2016-05-01) end(2017-02-28) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)
replace_regs, start(2017-04-15) end(2017-04-30) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)

* 2017 period 1
replace_regs, start(2017-05-01) end(2017-07-26) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)

* 2017 period 2
replace_regs, start(2017-07-27) end(2017-09-16) for_hire_size(17) private_size(17) ///
    for_hire_bag(12) private_bag(12)
replace_regs, start(2017-11-01) end(2018-02-28) for_hire_size(17) private_size(17) ///
    for_hire_bag(12) private_bag(12)
replace_regs, start(2018-04-15) end(2018-04-30) for_hire_size(17) private_size(17) ///
    for_hire_bag(12) private_bag(12)

* 2018
replace_regs, start(2018-05-01) end(2018-09-16) for_hire_size(17) private_size(17) ///
    for_hire_bag(12) private_bag(12)
replace_regs, start(2018-11-01) end(2019-02-28) for_hire_size(17) private_size(17) ///
    for_hire_bag(12) private_bag(12)
replace_regs, start(2019-04-15) end(2019-07-04) for_hire_size(17) private_size(17) ///
    for_hire_bag(12) private_bag(12)

* 2019
replace_regs, start(2019-07-05) end(2020-02-29) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)
replace_regs, start(2020-04-15) end(2020-04-30) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)

* 2020-2021
replace_regs, start(2020-05-01) end(2021-02-28) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)
replace_regs, start(2021-04-01) end(2021-04-30) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)
replace_regs, start(2021-05-01) end(2022-02-28) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)
replace_regs, start(2022-04-01) end(2022-08-29) for_hire_size(17) private_size(17) ///
    for_hire_bag(15) private_bag(15)

* 2022
replace_regs, start(2022-08-30) end(2023-02-28) for_hire_size(17) private_size(17) ///
    for_hire_bag(20) private_bag(20)
replace_regs, start(2023-04-01) end(2023-08-13) for_hire_size(17) private_size(17) ///
    for_hire_bag(20) private_bag(20)

* 2023
replace_regs, start(2023-08-14) end(2024-02-28) for_hire_size(18) private_size(17) ///
    for_hire_bag(15) private_bag(10)
replace_regs, start(2024-04-01) end(2024-04-30) for_hire_size(18) private_size(17) ///
    for_hire_bag(15) private_bag(10)

* 2024
replace_regs, start(2024-05-01) end(2025-02-28) for_hire_size(18) private_size(18) ///
    for_hire_bag(15) private_bag(15)
replace_regs, start(2025-04-01) end(2025-04-30) for_hire_size(18) private_size(18) ///
    for_hire_bag(15) private_bag(15)

* 2025
replace_regs, start(2025-05-01) end(2026-02-28) for_hire_size(18) private_size(18) ///
    for_hire_bag(15) private_bag(15)

	
* Label variables for clarity
label variable date "Calendar Date"
label variable season_open "Fishing Season Open (1=Yes, 0=No)"
label variable for_hire_boat_size_limit "For-hire Boat Size Limit (inches)"
label variable private_boat_size_limit "Private Boat Size Limit (inches)"
label variable for_hire_boat_bag_limit "For-hire Boat Bag Limit"
label variable private_boat_bag_limit "Private Boat Bag Limit"

renvarlab for_hire_boat_size_limit private_boat_size_limit for_hire_boat_bag_limit private_boat_bag_limit season_open, prefix(hadd_)

merge 1:1 date using `codregs', nogen

preserve 
keep date hadd_season_open hadd_for_hire_boat_size_limit hadd_for_hire_boat_bag_limit
renvarlab hadd*, predrop(5)
gen mode1="fh"
rename for_hire_boat_size_limit hadd_size_limit
rename for_hire_boat_bag_limit hadd_bag_limit
rename season_open hadd_season_open
tempfile haddfh
save `haddfh', replace 
restore

preserve 
keep date hadd_season_open hadd_private_boat_size_limit hadd_private_boat_bag_limit
renvarlab hadd*, predrop(5)
gen mode1="pr"
rename private_boat_size_limit hadd_size_limit
rename private_boat_bag_limit hadd_bag_limit
rename season_open hadd_season_open
tempfile haddpr
save `haddpr', replace 
restore


preserve 
keep date cod_season_open cod_for_hire_boat_size_limit cod_for_hire_boat_bag_limit
renvarlab cod*, predrop(4)
gen mode1="fh"
rename for_hire_boat_size_limit cod_size_limit
rename for_hire_boat_bag_limit cod_bag_limit
rename season_open cod_season_open
tempfile codfh
save `codfh', replace 
restore

preserve
keep date cod_season_open cod_private_boat_size_limit cod_private_boat_bag_limit
renvarlab cod*, predrop(4)
gen mode1="pr"
rename private_boat_size_limit cod_size_limit
rename private_boat_bag_limit cod_bag_limit
rename season_open cod_season_open
tempfile codpr
save `codpr', replace 
restore

u `haddfh', clear 
merge 1:1 mode1 date using `codfh', keep(3) nogen
tempfile fh
save `fh', replace

u `haddpr', clear 
merge 1:1 mode1 date using `codpr', keep(3) nogen
append using `fh'


merge 1:m date mode1 using `trips', keep(3) nogen

* add state level cod regs for 2015
* *2015 cod closed, but I adjust to allow harvest due to state regs as per Scott: "2015 was the first closure year and it took time for the states to get on board. The fishery was closed in federal waters, but the states of ME, NH, and MA allowed harvest as long as it occurred in state waters. MA had a bag=1, min size = 19" that year. Thus, MA anglers generally just followed the state regs no matter where they caught the fish because enforcement generally occurs on shore. ME did close their state fishery as well in 2015, but not until Aug. 8 that year. NH was the big culprit where they kept the 9 fish bag limit that year."

replace cod_season_open=1 if state=="MA" & date>=td(01may2015) & date<=td(31aug2015)
replace cod_size_limit=19 if state=="MA" & mode1=="fh" & date>=td(01may2015) & date<=td(31aug2015)
replace cod_size_limit=19 if state=="MA" & mode1=="pr" & date>=td(01may2015) & date<=td(31aug2015)
replace cod_bag_limit=1 if state=="MA" & mode1=="fh" & date>=td(01may2015) & date<=td(31aug2015)
replace cod_bag_limit=1 if state=="MA" & mode1=="pr"  & date>=td(01may2015) & date<=td(31aug2015)

replace cod_season_open=1 if state=="ME" & date>=td(01may2015) & date<=td(08aug2015)
replace cod_size_limit=21 if state=="ME" & mode1=="fh" & date>=td(01may2015) & date<=td(08aug2015)
replace cod_size_limit=21 if state=="ME" & mode1=="pr" & date>=td(01may2015) & date<=td(08aug2015)
replace cod_bag_limit=9 if state=="ME" & mode1=="fh" & date>=td(01may2015) & date<=td(08aug2015)
replace cod_bag_limit=9 if state=="ME" & mode1=="pr"  & date>=td(01may2015) & date<=td(08aug2015)

replace cod_season_open=1 if state=="NH" & date>=td(01may2015) & date<=td(31aug2015)
replace cod_size_limit=21 if state=="NH" & mode1=="fh" & date>=td(01may2015) & date<=td(31aug2015)
replace cod_size_limit=21 if state=="NH" & mode1=="pr" & date>=td(01may2015) & date<=td(31aug2015)
replace cod_bag_limit=9 if state=="NH" & mode1=="fh" & date>=td(01may2015) & date<=td(31aug2015)
replace cod_bag_limit=9 if state=="NH" & mode1=="pr" & date>=td(01may2015) & date<=td(31aug2015)

encode mode1, gen(mode2)
encode state, gen(state2)

gen fishing_year = year(date)
replace fishing_year = fishing_year - 1 if month(date) < 5

svyset psu_id [pweight= wp_int], strata(strat_id) singleunit(certainty)

gen yearmonth = ym(fishing_year, month)
format yearmonth %tm

replace cod_bag_limit=0 if cod_season_open==0
replace hadd_bag_limit=0 if hadd_season_open==0

gen both_open=1 if cod_season_open==1 & cod_season_open==1
mvencode both_open, mv(0)

gen jan1 = mdy(1,1,year)
gen doy = date - jan1 + 1

* fishing year starts May 1
gen fishyr_start = mdy(5,1,year(date))

* for Jan-Apr dates, use previous year's May 1
replace fishyr_start = mdy(5,1,year(date)-1) if month(date) < 5

* day of fishing year
gen dofy = date - fishyr_start + 1

gen dofy2 = dofy^2
gen dofy3 = dofy^3

gen doy2 = doy^2
gen doy3 = doy^3

gen cal_year = year(date)

* Tag months where cod is open
bysort cal_year month: egen cod_open_month = max(cod_season_open)

* Find first open cod month in each calendar year
bysort cal_year: egen first_cod_open_month = min(cond(cod_open_month == 1, month, .))

* Indicator for observations in the first cod-open month of that calendar year
gen first_cod_open_month_ind = ///
    cod_season_open == 1 & month == first_cod_open_month

label var first_cod_open_month_ind "First cod-open month of calendar year"

* Tag months where cod is open
bysort cal_year month: egen hadd_open_month = max(hadd_season_open)

* Find first open cod month in each calendar year
bysort cal_year: egen first_hadd_open_month = min(cond(hadd_open_month == 1, month, .))

* Indicator for observations in the first hadd-open month of that calendar year
gen first_hadd_open_month_ind = ///
    hadd_season_open == 1 & month == first_hadd_open_month

gen sqrt_cod_bag=sqrt(cod_bag_limit)


gen target_pop1=1 // all trips ME/NH/MA
gen target_pop2=1 if area_s=="WGOM"
mvencode target_pop*, mv(0) override

preserve

keep if target_pop2==1
drop if mode1=="sh"
drop dom_id

gen dom_id="1" if inlist(prim1_common, "atlanticcod", "haddock")
collapse (sum) wp_int, by(prim1_common)
gsort -wp
drop if prim==""
egen sum=sum(wp)
gen prop=wp/sum
gen cumul_prop = sum(prop)


replace prim1="sfsbsb" if inlist(prim1_common, "summerflounder", "blackseabass", "scup")
replace prim1="striperbluefish" if inlist(prim1_common, "stripedbass", "bluefish")
replace prim1="codhaddpoll" if inlist(prim1_common, "atlanticcod", "haddock", "pollock")
replace prim1="bluefintuna" if inlist(prim1_common, "bluefintuna")

replace prim1="other" if !inlist(prim1_common, "bluefintuna", "codhaddpoll", "striperbluefish", "sfsbsb") 


collapse (sum) wp_int, by(prim1_common)
gsort -wp
drop if prim==""
egen sum=sum(wp)
gen prop=wp/sum
gen cumul_prop = sum(prop)

*/
gen eligible_pop="all ME/NH/MA"
replace eligible_pop="ME/NH/MA - WGOM" if area_s=="WGOM"
replace eligible_pop="ME/NH/MA - WGOM - GF" if area_s=="WGOM" & inlist(dom_id, "1", "2", "3", "4", "5")

gen cod_trip=1 if area_s=="WGOM" & inlist(dom_id, "1")
gen hadd_trip=1 if area_s=="WGOM" & inlist(dom_id, "2")
gen poll_trip=1 if area_s=="WGOM" & inlist(dom_id, "3")
gen multi_trip=1 if area_s=="WGOM" & inlist(dom_id, "4")
gen other_trip=1 if area_s=="WGOM" & inlist(dom_id, "5")
*gen catchonly_trip=1 if area_s=="WGOM" & inlist(dom_id, "6")

*egen check=rowtotal(cod_trip-other_trip)
mvencode *_trip, mv(0) override

gen trip_type = .
replace trip_type = 0 if cod_trip==0 & hadd_trip==0 & poll_trip==0 & multi_trip==0
replace trip_type = 1 if cod_trip==1 
replace trip_type = 2 if hadd_trip==1
replace trip_type = 3 if poll_trip==1
replace trip_type = 4 if multi_trip==1



label define trip_type ///
    0 "Other" ///
    1 "Cod only" ///
    2 "Haddock only" ///
	3 "Pollock only" ///
    4 "Mixed cod/haddock/pollock" 
	
label values trip_type trip_type

tab trip_type, missing

save "C:\Users\andrew.carr-harris\Desktop\MRIP_data\historical_trips_cod_hadd.dta", replace 
save "E:\Lou_projects\groundfishRDM\2027_mgt_cycle\miscellaneous\historical_trips_cod_hadd.dta", replace 

/*
import delimited using "E:\Lou_projects\groundfishRDM\2027_mgt_cycle\miscellaneous\directed_trip_draws.csv", clear 
collapse (sum) dtrip, by(draw)
mean dtrip //231,012
*/
**************
* asc logit 
* Conditional/asclogit fishery choice analysis

use "C:\Users\andrew.carr-harris\Desktop\MRIP_data\historical_trips_cod_hadd.dta", clear

svyset psu_id [pweight = wp_int], strata(strat_id) singleunit(certainty)

global cf_years "(year==2025 & inlist(wave, 1, 2, 3, 4, 5)) | (year==2024 & inlist(wave, 6))"

* Unique trip ID
capture confirm variable tripid
if _rc {
    gen long tripid = _n
}

* Keep variables needed
keep tripid trip_type cod_season_open hadd_season_open ///
     cod_bag_limit hadd_bag_limit ///
     month mode2 state2 fishing_year wp_int target_pop* ///
     area year mode* eligible_pop wave first*

* Expand to five alternatives
expand 5
bysort tripid: gen alt = _n - 1

label define altlbl ///
    0 "Other" ///
    1 "Cod only" ///
    2 "Haddock only" ///
    3 "Pollock only" ///
    4 "Mixed cod/haddock/pollock", replace
label values alt altlbl

* Chosen alternative
gen chosen = (alt == trip_type)

* Alternative indicators
gen alt_cod  = alt == 1
gen alt_hadd = alt == 2
gen alt_poll = alt == 3
gen alt_mult = alt == 4

* Alternative-specific constants
gen asc_cod  = alt == 1
gen asc_hadd = alt == 2
gen asc_poll = alt == 3
gen asc_mult = alt == 4

* Indicators for alternatives affected by regulations
gen cod_alt  = inlist(alt, 1, 4)
gen hadd_alt = inlist(alt, 2, 4)

* Alternative-specific regulation variables
gen cod_open_alt  = cod_season_open  * cod_alt
gen hadd_open_alt = hadd_season_open * hadd_alt

gen cod_bag_alt  = cod_bag_limit  * cod_alt
gen hadd_bag_alt = hadd_bag_limit * hadd_alt

gen sqrt_cod_bag = sqrt(cod_bag_limit)
gen sqrt_cod_bag_alt = sqrt_cod_bag * cod_alt

* Month-specific cod-open effects
forvalues m = 1/12 {
    gen cod_open_m`m'_alt = cod_season_open * (month == `m') * cod_alt
}

* Month-specific haddock-open effects, if needed
forvalues m = 1/12 {
    gen hadd_open_m`m'_alt = hadd_season_open * (month == `m') * hadd_alt
}

sort tripid alt

asclogit chosen ///
cod_open_m1_alt cod_open_m2_alt cod_open_m3_alt cod_open_m4_alt ///
    cod_open_m5_alt cod_open_m6_alt cod_open_m7_alt cod_open_m8_alt ///
    cod_open_m9_alt cod_open_m10_alt cod_open_m11_alt cod_open_m12_alt ///
	hadd_open_m1_alt hadd_open_m2_alt hadd_open_m3_alt hadd_open_m4_alt ///
    hadd_open_m5_alt hadd_open_m6_alt hadd_open_m7_alt hadd_open_m8_alt ///
    hadd_open_m9_alt hadd_open_m10_alt hadd_open_m11_alt hadd_open_m12_alt ///
    [pweight = wp_int] if target_pop2 == 1, ///
    case(tripid) alternatives(alt) casevars(i.mode2 i.state2) ///
    vce(cluster tripid) or 

/*
asclogit chosen ///
cod_open_m1_alt cod_open_m2_alt cod_open_m3_alt cod_open_m4_alt ///
    cod_open_m5_alt cod_open_m6_alt cod_open_m7_alt cod_open_m8_alt ///
    cod_open_m9_alt cod_open_m10_alt cod_open_m11_alt cod_open_m12_alt ///
	i.hadd_open_alt ///
    [pweight = wp_int] if target_pop2 == 1, ///
    case(tripid) alternatives(alt) casevars(i.mode2 i.state2 ) ///
    vce(cluster tripid) or 
*/	
* Baseline utility and probabilities
predict double xb_base, xb

gen double expxb_base = exp(xb_base)
bysort tripid: egen double denom_base = total(expxb_base)
gen double p_base = expxb_base / denom_base

* Save baseline regulations
gen byte cod_season_open_base = cod_season_open
gen double cod_bag_limit_base = cod_bag_limit
gen double sqrt_cod_bag_base = sqrt_cod_bag
gen byte first_cod_open_month_ind_base = first_cod_open_month_ind

* Counterfactual: open cod in May
replace cod_season_open = 1 if month == 5
replace cod_bag_limit = 1 if month == 5
replace sqrt_cod_bag = sqrt(cod_bag_limit)
replace first_cod_open_month_ind = 1 if month == 5
replace first_cod_open_month_ind = 0 if month != 5

* Rebuild variables used in the model
capture drop cod_alt hadd_alt
gen byte cod_alt  = inlist(alt, 1, 4)
gen byte hadd_alt = inlist(alt, 2, 4)

forvalues m = 1/12 {
    capture drop cod_open_m`m'_alt
    gen double cod_open_m`m'_alt = ///
        cod_season_open * (month == `m') * cod_alt
}

forvalues m = 1/12 {
    capture drop hadd_open_m`m'_alt
    gen double hadd_open_m`m'_alt = ///
        hadd_season_open * (month == `m') * hadd_alt
}

capture drop cod_open_alt hadd_open_alt cod_bag_alt hadd_bag_alt sqrt_cod_bag_alt

gen double cod_open_alt = cod_season_open * cod_alt
gen double hadd_open_alt = hadd_season_open * hadd_alt

gen double cod_bag_alt = cod_bag_limit * cod_alt
gen double hadd_bag_alt = hadd_bag_limit * hadd_alt

gen double sqrt_cod_bag_alt = sqrt_cod_bag * cod_alt

* Counterfactual prediction
predict double xb_cf, xb

gen double expxb_cf = exp(xb_cf)
bysort tripid: egen double denom_cf = total(expxb_cf)
gen double p_cf = expxb_cf / denom_cf

* Restore baseline regulations
replace cod_season_open = cod_season_open_base
replace cod_bag_limit = cod_bag_limit_base
replace sqrt_cod_bag = sqrt_cod_bag_base
replace first_cod_open_month_ind = first_cod_open_month_ind_base

* Predicted weighted trips
gen double trips_base = wp_int * p_base
gen double trips_cf   = wp_int * p_cf
gen double trips_diff = trips_cf - trips_base

preserve
keep if $cf_years & target_pop2 == 1
collapse ///
    (sum) trips_base trips_cf trips_diff, ///
    by(alt month)
gen pct_change = 100 * (trips_cf / trips_base - 1)
list alt month trips_base trips_cf trips_diff pct_change, clean
restore

preserve
keep if $cf_years & target_pop2==1
gen other=1 if alt==0
collapse ///
    (sum) trips_base trips_cf trips_diff, ///
    by( other)
gen pct_change = 100 * (trips_cf / trips_base - 1)
list other  trips_base trips_cf trips_diff pct_change , clean
restore




*------------------------------------------------------------
* ASC logit: primary-target alternatives
*------------------------------------------------------------

use "C:\Users\andrew.carr-harris\Desktop\MRIP_data\historical_trips_cod_hadd.dta", clear

svyset psu_id [pweight = wp_int], strata(strat_id) singleunit(certainty)

global cf_years "(year==2025 & inlist(wave, 1, 2, 3, 4, 5)) | (year==2024 & inlist(wave, 6))"

* Unique trip ID
capture confirm variable tripid
if _rc {
    gen long tripid = _n
}

*------------------------------------------------------------
* 1. Create primary-target fishery categories
*------------------------------------------------------------

gen str20 prim1_group = "other"

replace prim1_group = "sfsbsb" if ///
    inlist(prim1_common, "summerflounder", "blackseabass", "scup")

replace prim1_group = "striperbluefish" if ///
    inlist(prim1_common, "stripedbass", "bluefish")

replace prim1_group = "codhaddpoll" if ///
    inlist(prim1_common, "atlanticcod", "haddock", "pollock")

replace prim1_group = "bluefintuna" if ///
    prim1_common == "bluefintuna"

gen trip_type_new = .
replace trip_type_new = 0 if prim1_group == "other"
replace trip_type_new = 1 if prim1_group == "sfsbsb"
replace trip_type_new = 2 if prim1_group == "striperbluefish"
replace trip_type_new = 3 if prim1_group == "codhaddpoll"
replace trip_type_new = 4 if prim1_group == "bluefintuna"

label define altlbl_new ///
    0 "Other" ///
    1 "Summer flounder / black sea bass / scup" ///
    2 "Striped bass / bluefish" ///
    3 "Cod / haddock / pollock" ///
    4 "Bluefin tuna", replace

label values trip_type_new altlbl_new

tab trip_type_new, missing

*------------------------------------------------------------
* 2. Keep variables and expand to alternatives
*------------------------------------------------------------

keep tripid trip_type_new cod_season_open hadd_season_open ///
     cod_bag_limit hadd_bag_limit ///
     month mode2 state2 fishing_year wp_int target_pop* ///
     area year mode* eligible_pop wave first*

expand 5
bysort tripid: gen alt = _n - 1
label values alt altlbl_new

gen chosen = (alt == trip_type_new)

* Diagnostics
bysort tripid: egen nchosen = total(chosen)
tab nchosen
drop if nchosen != 1
drop nchosen

bysort tripid: assert _N == 5

*------------------------------------------------------------
* 3. Alternative indicators
*------------------------------------------------------------

gen alt_other          = alt == 0
gen alt_sfsbsb         = alt == 1
gen alt_striperblue    = alt == 2
gen alt_codhaddpoll    = alt == 3
gen alt_bluefintuna    = alt == 4

* Alternative-specific constants
* Other is base
gen asc_sfsbsb      = alt == 1
gen asc_striperblue = alt == 2
gen asc_codhaddpoll = alt == 3
gen asc_bluefintuna = alt == 4

*------------------------------------------------------------
* 4. Regulation effects: starting specification
*------------------------------------------------------------

* Preferred starting point:
* cod and haddock regulations directly affect the cod/haddock/pollock alternative.
gen cod_alt  = alt_codhaddpoll
gen hadd_alt = alt_codhaddpoll

gen cod_open_alt  = cod_season_open  * cod_alt
gen hadd_open_alt = hadd_season_open * hadd_alt

gen cod_bag_alt  = cod_bag_limit  * cod_alt
gen hadd_bag_alt = hadd_bag_limit * hadd_alt

gen sqrt_cod_bag = sqrt(cod_bag_limit)
gen sqrt_cod_bag_alt = sqrt_cod_bag * cod_alt

* Month-specific cod-open effects
forvalues m = 1/12 {
    gen cod_open_m`m'_alt = cod_season_open * (month == `m') * cod_alt
}

* Month-specific haddock-open effects
forvalues m = 1/12 {
    gen hadd_open_m`m'_alt = hadd_season_open * (month == `m') * hadd_alt
}

sort tripid alt

*------------------------------------------------------------
* 5. Starting model:
* cod/haddock openings affect codhaddpoll directly
*------------------------------------------------------------

asclogit chosen ///
    cod_open_m1_alt cod_open_m2_alt cod_open_m3_alt cod_open_m4_alt ///
    cod_open_m5_alt cod_open_m6_alt cod_open_m7_alt cod_open_m8_alt ///
    cod_open_m9_alt cod_open_m10_alt cod_open_m11_alt cod_open_m12_alt ///
    [pweight = wp_int] if target_pop2 == 1, ///
    case(tripid) alternatives(alt) ///
    casevars(i.mode2 i.state2) ///
    vce(cluster tripid) or
/*
asclogit chosen ///
    cod_open_m1_alt cod_open_m2_alt cod_open_m3_alt cod_open_m4_alt ///
    cod_open_m5_alt cod_open_m6_alt cod_open_m7_alt cod_open_m8_alt ///
    cod_open_m9_alt cod_open_m10_alt cod_open_m11_alt cod_open_m12_alt ///	
	i.hadd_open_alt ///
	 [pweight = wp_int] if target_pop2 == 1, ///
    case(tripid) alternatives(alt) ///
    casevars(i.mode2 i.state2) ///
    vce(cluster tripid) or
		*/
	*------------------------------------------------------------
* Baseline prediction
*------------------------------------------------------------

predict double xb_base, xb

gen double expxb_base = exp(xb_base)
bysort tripid: egen double denom_base = total(expxb_base)
gen double p_base = expxb_base / denom_base

* Save baseline regulations
gen byte cod_season_open_base = cod_season_open
gen double cod_bag_limit_base = cod_bag_limit
gen double sqrt_cod_bag_base = sqrt_cod_bag

*------------------------------------------------------------
* Counterfactual: open cod in May
*------------------------------------------------------------

replace cod_season_open = 1 if month == 5
replace cod_bag_limit = 1 if month == 5
replace sqrt_cod_bag = sqrt(cod_bag_limit)

* Rebuild variables used in starting model
capture drop cod_alt hadd_alt
gen byte cod_alt  = alt_codhaddpoll
gen byte hadd_alt = alt_codhaddpoll

capture drop cod_open_alt hadd_open_alt cod_bag_alt hadd_bag_alt sqrt_cod_bag_alt

gen double cod_open_alt  = cod_season_open  * cod_alt
gen double hadd_open_alt = hadd_season_open * hadd_alt
gen double cod_bag_alt   = cod_bag_limit    * cod_alt
gen double hadd_bag_alt  = hadd_bag_limit   * hadd_alt
gen double sqrt_cod_bag_alt = sqrt_cod_bag  * cod_alt

forvalues m = 1/12 {
    capture drop cod_open_m`m'_alt
    gen double cod_open_m`m'_alt = ///
        cod_season_open * (month == `m') * cod_alt
}

forvalues m = 1/12 {
    capture drop hadd_open_m`m'_alt
    gen double hadd_open_m`m'_alt = ///
        hadd_season_open * (month == `m') * hadd_alt
}

* If using sensitivity model, rebuild these too
capture drop cod_open_sfsbsb_alt cod_open_striperblue_alt ///
             cod_open_codhaddpoll_alt cod_open_bluefin_alt

gen double cod_open_sfsbsb_alt      = cod_season_open * alt_sfsbsb
gen double cod_open_striperblue_alt = cod_season_open * alt_striperblue
gen double cod_open_codhaddpoll_alt = cod_season_open * alt_codhaddpoll
gen double cod_open_bluefin_alt     = cod_season_open * alt_bluefintuna

* Counterfactual prediction
predict double xb_cf, xb

gen double expxb_cf = exp(xb_cf)
bysort tripid: egen double denom_cf = total(expxb_cf)
gen double p_cf = expxb_cf / denom_cf

* Restore baseline regulations
replace cod_season_open = cod_season_open_base
replace cod_bag_limit = cod_bag_limit_base
replace sqrt_cod_bag = sqrt_cod_bag_base

* Predicted weighted trips
gen double trips_base = wp_int * p_base
gen double trips_cf   = wp_int * p_cf
gen double trips_diff = trips_cf - trips_base

preserve
keep if $cf_years & target_pop2 == 1
collapse ///
    (sum) trips_base trips_cf trips_diff, ///
    by(alt month)
gen pct_change = 100 * (trips_cf / trips_base - 1)
list alt month trips_base trips_cf trips_diff pct_change, clean
restore

preserve
keep if $cf_years & target_pop2==1
gen other=1 if alt==0
collapse ///
    (sum) trips_base trips_cf trips_diff, ///
    by( alt)
gen pct_change = 100 * (trips_cf / trips_base - 1)
list alt  trips_base trips_cf trips_diff pct_change , clean
restore







**************
* Conditional logit analysis

* four alternatives - month specific cod open effects

u "C:\Users\andrew.carr-harris\Desktop\MRIP_data\historical_trips_cod_hadd.dta", clear 
svyset psu_id [pweight= wp_int], strata(strat_id) singleunit(certainty)
global cf_years "(year==2025 & inlist(wave, 1, 2, 3, 4, 5)) | (year==2024 & inlist(wave, 6))"

qui{
* Reshape data into format for conditional logit
* Unique trip ID 
capture confirm variable tripid
if _rc {
    gen long tripid = _n
}

* Keep variables needed for the model
keep tripid trip_type cod_season_open hadd_season_open cod_bag hadd_bag ///
     month mode2 state2 fishing_year wp_int target_pop* area year mode* eligible_pop wave first*

* Expand to four alternatives
expand 5
bysort tripid: gen alt = _n - 1

label define altlbl ///
    0 "Other" ///
    1 "Cod only" ///
    2 "Haddock only" ///
	3 "Pollock only" ///
    4 "Mixed cod/haddock/pollock" 

label values alt altlbl

* Chosen alternative
gen chosen = (alt == trip_type)

* Alternative indicators
gen alt_cod  = (alt == 1)
gen alt_hadd = (alt == 2)
gen alt_poll = (alt == 3)
gen alt_mult = (alt == 4)

* Regulation variables only enter alternatives they plausibly affect
gen cod_open_alt  = cod_season_open  * (alt == 1 | alt == 4 )
gen hadd_open_alt = hadd_season_open * ( alt == 2 | alt == 4 )

gen cod_bag_alt  = cod_bag_limit  * (alt == 1 |  alt == 4 )
gen hadd_bag_alt = hadd_bag * ( alt == 2 |  alt == 4 )

gen sqrt_cod_bag  = sqrt(cod_bag_limit)
gen sqrt_cod_bag_alt  = sqrt_cod_bag* (alt == 1 | alt == 4 )

* Month interactions with cod-open effect
foreach m of numlist 1/12 {
    gen cod_open_m`m'_alt = cod_season_open * (month == `m') *  (alt == 1 | alt == 4 )
}

* Month interactions with hadd-open effect
foreach m of numlist 1/12 {
    gen hadd_open_m`m'_alt = hadd_season_open * (month == `m') * ( alt == 2 | alt == 4 )
}

* Optional: alternative-specific constants
* Do not include one for Other if Other is the base
gen asc_cod  = alt == 1
gen asc_hadd = alt == 2
gen asc_poll = alt == 3
gen asc_mult = alt == 4

}
/*
clogit chosen ///
    asc_cod asc_poll asc_hadd alt_mult asc_catchonly ///
    cod_open_m4_alt ///
    cod_open_m5_alt cod_open_m6_alt cod_open_m7_alt cod_open_m8_alt ///
    cod_open_m9_alt cod_open_m10_alt cod_open_m11_alt cod_open_m12_alt ///
	hadd_open_m4_alt ///
    hadd_open_m5_alt hadd_open_m6_alt  ///
    [pweight = wp_int] if target_pop2==1 , ///
    group(tripid) vce(cluster tripid)
	*/

clogit chosen ///
    asc_cod asc_poll asc_hadd alt_mult  ///
    cod_open_m1_alt cod_open_m2_alt cod_open_m3_alt cod_open_m4_alt ///
    cod_open_m5_alt cod_open_m6_alt cod_open_m7_alt cod_open_m8_alt ///
    cod_open_m9_alt cod_open_m10_alt cod_open_m11_alt cod_open_m12_alt /// 
    [pweight = wp_int] if target_pop2==1 , ///
    group(tripid) vce(cluster tripid)

	
	
	
qui{
* 1. Baseline predicted probabilities
predict double xb_base, xb

gen double expxb_base = exp(xb_base)
bysort tripid: egen double denom_base = total(expxb_base)
gen double p_base = expxb_base / denom_base

* 2. Save baseline regulations
gen byte cod_season_open_base = cod_season_open
gen double cod_bag_base = cod_bag_limit
gen double sqrt_cod_bag_base = sqrt_cod_bag

* 3. Counterfactual: open cod in May
replace cod_season_open = 1 if month == 5
replace cod_bag_limit = 1 if month == 5   // change 1 to desired May bag limit
replace sqrt_cod_bag = sqrt(1) if month == 5   // change 1 to desired May bag limit

*replace hadd_season_open = 0 if month == 5
*replace hadd_bag_limit = 0 if month == 5   // change 1 to desired May bag limit

* 4. Rebuild variables used in the model
capture drop cod_alt hadd_alt poll_alt
gen byte cod_alt  = inlist(alt, 1,  4)
gen byte hadd_alt = inlist(alt,  2, 4)
gen byte poll_alt = inlist(alt, 3, 4)

forvalues m = 1/12 {
    capture drop cod_open_m`m'_alt
    gen double cod_open_m`m'_alt = ///
        cod_season_open * (month == `m') * cod_alt
}


forvalues m = 1/12 {
    capture drop hadd_open_m`m'_alt
    gen double hadd_open_m`m'_alt = ///
        hadd_season_open * (month == `m') * hadd_alt
}

capture drop cod_bag_alt sqrt_cod_bag_alt
gen double cod_bag_alt = cod_bag_limit * cod_alt
gen double sqrt_cod_bag_alt = sqrt_cod_bag * cod_alt

capture drop hadd_open_alt
gen double hadd_open_alt = hadd_season_open * hadd_alt

capture drop cod_open_alt
gen double cod_open_alt = cod_season_open * cod_alt

capture drop hadd_bag_alt
gen double hadd_bag_alt = hadd_bag * hadd_alt

* 5. Counterfactual predicted probabilities
predict double xb_cf, xb

gen double expxb_cf = exp(xb_cf)
bysort tripid: egen double denom_cf = total(expxb_cf)
gen double p_cf = expxb_cf / denom_cf

* 6. Restore baseline regulations
replace cod_season_open = cod_season_open_base
replace cod_bag_limit = cod_bag_base
replace sqrt_cod_bag = sqrt_cod_bag_base
	
gen double trips_base = wp_int * p_base
gen double trips_cf   = wp_int * p_cf
gen double trips_diff = trips_cf - trips_base
}

preserve
keep if $cf_years & target_pop2==1
gen other=1 if alt==0
collapse ///
    (sum) trips_base trips_cf trips_diff, ///
    by( other)
gen pct_change = 100 * (trips_cf / trips_base - 1)
list other  trips_base trips_cf trips_diff pct_change , clean
restore

preserve
keep if $cf_years & target_pop2==1
collapse ///
    (sum) trips_base trips_cf trips_diff, ///
    by(alt month)

gen pct_change = 100 * (trips_cf / trips_base - 1)
list alt month  trips_base trips_cf trips_diff pct_change , clean
restore










/*
u "C:\Users\andrew.carr-harris\Desktop\MRIP_data\historical_trips_cod_hadd.dta", clear 

gen all_trips=wp_int
gen gom_trips=wp_int*target_pop2
gen gom_gf_trips=wp_int*target_pop3
gen gom_cod_trips=wp_int*cod_trip
gen gom_hadd_trips=wp_int*hadd_trip

collapse (sum) all_trips gom_trips gom_gf_trips gom_cod_trips gom_hadd_trips, by(year )
/*
gen ym= ym(year, month)
format ym %tm
tsset ym
*/
tsset year
tsline  gom_trips gom_gf_trips gom_cod_trips if year<=2016, tline(2010m5 2011m5 2012m5 2013m5 2014m5 2015m5 2016m5 2017m5 2018m5 ///
															2019m5 2020m5 2021m5 2022m5 2023m5 2024m5)

tsline gom_gf_trips gom_cod_trips if year>2016, tline(2010m5 2011m5 2012m5 2013m5 2014m5 2015m5 2016m5 2017m5 2018m5 ///
															2019m5 2020m5 2021m5 2022m5 2023m5 2024m5)
tsline gom_hadd_trips gom_cod_trips if year<=2016, tline(2010m5 2011m5 2012m5 2013m5 2014m5 2015m5 2016m5 2017m5 2018m5 ///
															2019m5 2020m5 2021m5 2022m5 2023m5 2024m5)
tsline gom_hadd_trips gom_cod_trips if year>2016, tline( 2016m5 2017m5 2018m5 ///
															2019m5 2020m5 2021m5 2022m5 2023m5 2024m5)															
	tsline gom_hadd_trips gom_cod_trips	, tlab(#15)	ylab(#20)		
	
*/