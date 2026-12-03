
global input_dir "E:\Lou_projects\new_mrip_data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"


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
		*local yr 2012
		*local wave 4
        local yw = `yr' * 10 + `wave'

        capture confirm file "$input_dir/trip_`yw'.dta"
        if _rc continue

        capture confirm file "$input_dir/catch_`yw'.dta"
        if _rc continue

        di as text "Processing year-wave `yw'"

        tempfile tl1 cl1

        use "$input_dir/trip_`yw'.dta", clear
        renvarlab, lower
        keep if year == `yr' & wave == `wave'
        count
        if r(N) == 0 continue

        sort year strat_id psu_id id_code
        save `tl1', replace
		
        use "$input_dir/catch_`yw'.dta", clear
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
		replace prim1_common="stripedbass" if (prim1_common=="atlanticmackerel" & prim2_common=="stripedbass")

        drop _merge

        keep if inlist(st, 23, 33, 25)

        count
        if r(N) == 0 continue

		* classify trips
      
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
		

        merge m:1 intsite state using `mrip_sites', keep(1 3)
        drop _merge

        gen str3 area_s = "XX"
        replace area_s = "WGOM" if st2 == "33"
        replace area_s = nmfs_stock_area if inlist(st2, "25", "23")


        keep strat_id psu_id id_code  area_s mode1 wp_int year state wave prim1_common prim2_common hrsf area ffdays2 ffdays12 party boat_hrs dist gear prim1 prim2 area_x mode_fx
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

*extract species numeric to common_name identifiers
preserve 
keep prim1 prim1_common
drop if prim1_common==""
drop if strmatch(prim1_common, "*unidentified*")==1
duplicates drop 
tempfile prim1
save `prim1'
restore

preserve 
keep prim2 prim2_common
drop if prim2_common==""
drop if strmatch(prim2_common, "*unidentified*")==1
duplicates drop 
tempfile prim2
save `prim2'
restore

preserve
u  `prim2', clear 
rename prim2 prim1
rename prim2_common prim1_common
append using `prim1'
duplicates drop 
save "$output_dir\prim1.dta", replace
restore

preserve
u  `prim1', clear 
rename prim1 prim2
rename prim1_common prim2_common
append using `prim2'
duplicates drop 
save "$output_dir\prim2.dta", replace
restore

drop prim1 prim2
drop mode1
destring mode_fx, gen(mode) 
*replace prim1_common="tuna" if inlist(prim1_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")
*replace prim2_common="tuna" if inlist(prim2_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")

save "$output_dir/trip_data.dta", replace 

