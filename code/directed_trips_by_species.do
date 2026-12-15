
macro drop _all

global input_dir "E:\Lou_projects\new_mrip_data"
global output_dir "C:\Users\andrew.carr-harris\Desktop\Git\recreational-fishery-choice\data"
cd "E:\Lou_projects\new_mrip_data"

* Estimates by state, mode, month
set seed 03211990

global yearlist 2010 2011 2012 2013 2014 2015 2016 2017 2018 2019 ///
    2020 2021 2022 2023 2024 2025

local wavelist 1 2 3 4 5 6

foreach year in $yearlist {
    foreach wave in `wavelist' {
		
capture confirm file "trip_`year'`wave'.dta"
if _rc==0{
	use trip_`year'`wave'.dta, clear
	renvarlab, lower
	save trip_`year'`wave'.dta, replace
}

else{
	
}

capture confirm file "catch_`year'`wave'.dta"
if _rc==0{
	use catch_`year'`wave'.dta, clear
	renvarlab, lower
	save catch_`year'`wave'.dta, replace
}

else{
	
}

capture confirm file "size_`year'`wave'.dta"
if _rc==0{
	use size_`year'`wave'.dta, clear
	renvarlab, lower
	save size_`year'`wave'.dta, replace
}

else{
	
}

	}
}



*------------------------------------------------------------*
* Build catch file list
*------------------------------------------------------------*

global catchlist

foreach year in $yearlist {
    foreach wave in `wavelist' {

        capture confirm file "catch_`year'`wave'.dta"

        if _rc == 0 {
            use "catch_`year'`wave'.dta", clear
            quietly count

		if r(N) > 0 {
			global catchlist "$catchlist catch_`year'`wave'.dta"
		}
        }
    }
}


*------------------------------------------------------------*
* Build trip file list
*------------------------------------------------------------*

global triplist

foreach year in $yearlist {
    foreach wave in `wavelist' {

        capture confirm file "trip_`year'`wave'.dta"

        if _rc == 0 {
			u "trip_`year'`wave'.dta", clear
            quietly count

		if r(N) > 0 {
			global triplist "$triplist trip_`year'`wave'.dta"
		}
        }
    }
}


*------------------------------------------------------------*
* Compile trip files
*------------------------------------------------------------*
clear
tempfile tl1 cl1

dsconcat $triplist

* dtrip will be used to estimate total directed trips
gen dtrip = 1

sort year strat_id psu_id id_code
save `tl1', replace


*------------------------------------------------------------*
* Compile catch files
*------------------------------------------------------------*

clear
dsconcat $catchlist

sort year strat_id psu_id id_code
replace common = subinstr(lower(common), " ", "", .)

save `cl1', replace


*------------------------------------------------------------*
* Merge trip and catch data
*------------------------------------------------------------*

use `tl1', clear

merge 1:m year strat_id psu_id id_code using `cl1', keep(1 3)

replace common = subinstr(lower(common), " ", "", .)
replace prim1_common = subinstr(lower(prim1_common), " ", "", .)
replace prim2_common = subinstr(lower(prim2_common), " ", "", .)

drop _merge


*------------------------------------------------------------*
* Build MRIP site lookup
*------------------------------------------------------------*

preserve

import delimited using "E:\Lou_projects\groundfishRDM\2027_mgt_cycle\miscellaneous\MRIP_COD_ALL_SITE_LIST.csv", clear

keep if inlist(state, "MA", "ME", "NH")

keep state intsite nmfs_stock_area nmfs_stat_area

replace nmfs_stock_area = "WGOM" if inlist(nmfs_stat_area, 521, 526, 541, 514, 513, 515)
replace nmfs_stock_area = "XX" if !inlist(nmfs_stat_area, 521, 526, 541, 514, 513, 515)

keep nmfs_stock_area intsite nmfs_stat_area state 
duplicates drop

tempfile mrip_sites
save `mrip_sites', replace

restore



*------------------------------------------------------------*
* Restrict to relevant states
*------------------------------------------------------------*

keep if inlist(st, 25, 23, 33)

gen state = "MA" if st == 25
replace state = "ME" if st == 23
replace state = "NH" if st == 33


*------------------------------------------------------------*
* Construct identifiers
*------------------------------------------------------------*

tostring wave, gen(w2)
tostring year, gen(year2)

gen st2 = string(st, "%02.0f")


*------------------------------------------------------------*
* Construct fishing mode
*------------------------------------------------------------*

gen mode1 = "sh" if inlist(mode_fx, "1", "2", "3")
replace mode1 = "pr" if mode_fx == "7"
replace mode1 = "fh" if inlist(mode_fx, "4", "5")


*------------------------------------------------------------*
* Construct trip date
*------------------------------------------------------------*

gen date = substr(id_code, 6, 8)
gen month1 = substr(date, 5, 2)
gen day1 = substr(date, 7, 2)

drop if inlist(day1, "9x", "xx")

destring day1, replace
destring month, replace

gen date2 = dmy(day1, month, year)
format date2 %td


*------------------------------------------------------------*
* Merge MRIP site information
*------------------------------------------------------------*

merge m:1 intsite state using `mrip_sites', keep(1 3)
drop _merge

gen str3 area_s = "XX"
replace area_s = "WGOM" if st2 == "33"
replace area_s = nmfs_stock_area if inlist(st2, "25", "23")

*replace prim1_common="tuna" if inlist(prim1_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")


* Standardize tuna targeting variable
*replace prim1_common = "tuna" if inlist(prim1_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")

* Species for directed-trip estimates
*local specieslist acadianredfish atlanticcod blackseabass bluefish blueshark haddock littletunny pollock scup shortfinmako stripedbass summerflounder tautog bluefintuna yellowfintuna winterflounder

replace prim1_common="stripedbass" if (prim1_common=="atlanticmackerel" & prim2_common=="stripedbass")
replace prim1_common="notspecified" if (prim1_common=="")

levelsof prim1_common, local(specieslist)

levelsof year, local(yrz)
* Save full merged MRIP dataset
tempfile mrip_full directed_trip_results
save `mrip_full', replace

* Create empty results file
clear
set obs 0
gen str2 state = ""
gen str2 mode = ""
gen str30 species = ""
gen double dtrip = .
gen double se = .
gen int year = .
save `directed_trip_results', replace

foreach y of local yrz{
	use `mrip_full', clear
	keep if year==`y'
	tempfile mrip_year
	save `mrip_year', replace 
	
foreach s of local specieslist {

    di as text "Estimating directed trips for `s'"
	use `mrip_year', clear


    *------------------------------------------------------------*
    * Define species domain
    * Domain 1 = caught and/or targeted species
    * Domain 2 = all other trips
    *------------------------------------------------------------*

    gen str1 dom_id = "2"
    *replace dom_id = "1" if common == "`s'"
    replace dom_id = "1" if prim1_common == "`s'"

    *------------------------------------------------------------*
    * Deal with group catch
    *
    * gc_flag identifies whether any record within the trip is
    * associated with the species domain.
    *
    * claim_flag identifies whether the species was claimed as
    * part of grouped catch.
    *------------------------------------------------------------*
	
	/*
    replace claim = 0 if missing(claim)

    gen double domain_claim = claim if common == "`s'"
    replace domain_claim = 0 if missing(domain_claim)

    bysort year strat_id psu_id leader (dom_id): gen str1 gc_flag = dom_id[1]
    bysort year strat_id psu_id leader (domain_claim): gen double claim_flag = domain_claim[_N]

    replace dom_id = "1" if dom_id == "2" & claim_flag > 0 & gc_flag == "1"
	*/
    *------------------------------------------------------------*
    * Define estimation domains: state × mode × domain × year
    *------------------------------------------------------------*

    gen str80 my_dom_id_string = state + "_" + mode1 + "_" + dom_id + "_" + year2+"_"+area_s
    replace my_dom_id_string = strtrim(my_dom_id_string)
    encode my_dom_id_string, gen(my_dom_id)

    *------------------------------------------------------------*
    * Keep one observation per trip
    *
    * Sorting by dom_id ensures domain 1 is retained whenever
    * any record from the trip is classified as directed.
    *------------------------------------------------------------*

    bysort year wave strat_id psu_id id_code (dom_id): gen count_obs1 = _n
    keep if count_obs1 == 1

    * Survey design
    replace wp_int = 0 if wp_int <= 0
    svyset psu_id [pweight=wp_int], strata(strat_id) singleunit(certainty)

    * Save lookup between encoded and string domain identifiers
    preserve
        keep my_dom_id my_dom_id_string
        duplicates drop
        tempfile domains
        save `domains', replace
    restore

    *------------------------------------------------------------*
    * Estimate total directed trips
    *------------------------------------------------------------*

    svy: total dtrip, over(my_dom_id)

    xsvmat, from(r(table)') rownames(rname) names(col) norestor

    split rname, parse("@")
    drop rname1
    split rname2, parse(".")
    drop rname2 rname22
    rename rname21 my_dom_id
    destring my_dom_id, replace

    merge 1:1 my_dom_id using `domains', keep(3) nogen
    drop my_dom_id rname

    * Recover state, mode, domain and year
    split my_dom_id_string, parse("_")
    rename my_dom_id_string1 state
    rename my_dom_id_string2 mode
    rename my_dom_id_string3 common_dom
    rename my_dom_id_string4 year
    rename my_dom_id_string5 area_s

    * Keep directed-trip domain only
    keep if common_dom == "1"

    gen species = "`s'"

    keep state mode species area_s b se year
    rename b dtrip
    destring year, replace

    *------------------------------------------------------------*
    * Append species estimates to master results
    *------------------------------------------------------------*

    append using `directed_trip_results'
    save `directed_trip_results', replace
}
}
*------------------------------------------------------------*
* Final directed-trip estimates
*------------------------------------------------------------*

use `directed_trip_results', clear
*drop if missing(year)

order species state mode year dtrip se
sort species state mode year

save "$output_dir/dtrip_estimates_by_species.dta", replace




use "$output_dir/dtrip_estimates_by_species.dta", clear

su dtrip if state=="MA" & species=="bluefish" & year==2024
format dtrip %12.0gc
drop if mode=="sh"
drop if area!="WGOM"

tab species

gen notspecified=1 if species=="notspecified"
gen genus=1 if strmatch(species, "*genus*")==1  |  strmatch(species, "*family*")==1 
gen unidentified=1 if strmatch(species, "*unidentified*")==1


su dtrip
local total=`r(sum)'
di "total = `total'"

su dtrip if notspecified==1
local notspecified=`r(sum)'
di "notspecified = `notspecified'"
local prop_notspecified=(`notspecified'/`total')*100
di "prop_notspecified = `prop_notspecified'"

su dtrip if genus==1
local genus=`r(sum)'
di "genus = `genus'"
local prop_genus=(`genus'/`total')*100
di "prop_genus = `prop_genus'"

su dtrip if unidentified==1
local unidentified=`r(sum)'
di "unidentified = `unidentified'"
local prop_unidentified=(`unidentified'/`total')*100
di "prop_unidentified = `prop_unidentified'"




drop if strmatch(species, "*genus*")==1 |   strmatch(species, "*unidentified*")==1 |  strmatch(species, "*family*")==1 | species=="notspecified"
*  |  strmatch(species, "*mackerel*")==1 
*drop if species=="tunagenus"
*drop if species=="unidentifiedsharks"
*drop if species=="atlanticmackerel"
collapse (sum) dtrip, by(species )
egen total_dtrip = total(dtrip)
gen prop = dtrip / total_dtrip
gsort  -dtrip
gen cumulative_prop = sum(prop)
gen rank = _n
drop total


collapse (sum) dtrip, by(species mode)
egen total_dtrip = total(dtrip), by(mode)
gen prop = dtrip / total_dtrip
gsort mode -dtrip
by mode: gen cumulative_prop = sum(prop)
bysort mode: gen rank = _n
format total %12.0gc
drop total
keep if rank<=15







use "$output_dir/dtrip_estimates_by_species.dta", clear

su dtrip if state=="MA" & species=="bluefish" & year==2024
format dtrip %12.0gc
drop if mode=="sh"
drop if area!="WGOM"

drop if strmatch(species, "*genus*")==1 |   strmatch(species, "*unidentified*")==1 |  strmatch(species, "*family*")==1 | species=="notspecified"
replace species="littletunny_bonito" if inlist(species, "littletunny", "atlanticbonito")		   
replace species="redpolshakecusk" if inlist(species, "acadianredfish", "pollock", "silverhake", "cusk")	 

collapse (sum) dtrip, by(species mode)
egen total_dtrip = total(dtrip), by(mode)
gen prop = dtrip / total_dtrip
gsort mode -dtrip
by mode: gen cumulative_prop = sum(prop)
bysort mode: gen rank = _n
format total %12.0gc
