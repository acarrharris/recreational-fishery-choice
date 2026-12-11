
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
		replace prim1_common="littletunny_bonito" if inlist(prim1_common, "littletunny", "atlanticbonito")		   
		replace common="littletunny_bonito" if inlist(common, "littletunny", "atlanticbonito")		   

		replace prim1_common="redpolshakecusk" if inlist(prim1_common,"acadianredfish", "pollock", "silverhake", "cusk")	
		replace common="redpolshakecusk" if inlist(common, "acadianredfish", "pollock", "silverhake", "cusk")	 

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

		* Top 15 alternatives
		* Species-specific catch, harvest, and release totals
		/*local species littletunny_bonito atlanticcod atlanticmackerel blackseabass bluefintuna bluefish blueshark ///
							haddock pollock scup stripedbass summerflounder tautog winterflounder ///
							silverhake cusk acadianredfish shortfinmako*/

		local species littletunny_bonito atlanticcod atlanticmackerel blackseabass bluefintuna bluefish blueshark ///
							haddock scup stripedbass summerflounder tautog winterflounder ///
							shortfinmako redpolshakecusk

		foreach s of local species {
			foreach metric in catch claim harvest landing release {
				local source = cond("`metric'"=="catch", "tot_cat", "`metric'")
				gen double tmp_`metric'=cond(common=="`s'", `source', 0)
				bysort strat_id psu_id id_code: egen double `metric'_`s'=total(tmp_`metric')
				drop tmp_`metric'
			}
		}
		
		
		bysort year strat_id psu_id id_code: gen count_obs1=_n

		keep if count_obs1==1 // This keeps only one record for trips with catch of multiple species. We have already computed catch of the species of interest above and saved these in a trip-row


        keep strat_id psu_id id_code  area_s mode1 wp_int year state wave prim1_common prim2_common ///
				hrsf area ffdays2 ffdays12 party boat_hrs dist gear prim1 prim2 area_x catch* claim* harvest* release* mode_fx
				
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

destring mode_fx, gen(mode)
*replace prim1_common="tuna" if inlist(prim1_common, "bigeyetuna", "bluefintuna", "tunagenus", "yellowfintuna")
*replace prim1_common=prim2_common if prim1_common=="" & prim2_common!=""



gen in_sample=(inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(prim1_common, "blueshark", "haddock", "scup") | ///
                    inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder") | ///
						inlist(prim1_common, "shortfinmako") | ///
						inlist(prim1_common, "redpolshakecusk")) & ///
                   inlist(mode1, "pr", "fh") & area_s=="WGOM"

encode mode1, gen(mode2)
save "$output_dir/catch_per_trip_data.dta", replace 
		

		
		
		
* ------------------------------------------------------------------------------
* Identify state-date-mode combinations needed by the choice model
* ------------------------------------------------------------------------------
clear
tempfile availability_full
tempname post_avail

postfile `post_avail' double date byte mode str20 species str12 metric ///
    double availability availability_se long availability_n ///
    using `availability_full', replace

local species littletunny_bonito atlanticcod atlanticmackerel blackseabass bluefintuna bluefish blueshark ///
					haddock  scup stripedbass summerflounder tautog winterflounder ///
							shortfinmako redpolshakecusk


local lookback 14

preserve
u "$output_dir/catch_per_trip_data.dta", clear
levelsof year, local(yrs) 
restore

foreach y of local yrs {
    local prev_y = `y' - 1
	*local y 2024

    use "$output_dir/catch_per_trip_data.dta", clear

    keep if inlist(year, `y')

    * Build candidate choice dates from the target year only.
    preserve
        keep if year == `y' & in_sample == 1 & !missing(date) & ///
            inlist(mode2, 1, 2)
        keep date 
        duplicates drop
		expand 2
		bysort date: gen n=_n
		gen mode2=1 if n==1
		replace mode2=2 if n==2
        keep date mode2
        duplicates drop
        isid date mode2
        tempfile choice_cells
        save `choice_cells', replace
    restore

    * Build the list of catch outcomes once.
    local outcome_vars
    foreach s of local species {
        local outcome_vars `outcome_vars' catch_`s'
    }

    use `choice_cells', clear
	levelsof mode2, local(mds) 
    foreach m of local mds {
         levelsof date if mode2 == `m', local(dates_`m')
    }

    use "$output_dir/catch_per_trip_data.dta", clear
    keep if inlist(year, `y')
    svyset psu_id [pweight=wp_int], strata(strat_id) singleunit(certainty)
    egen long survey_cohort = group(year wave)
    gen byte avail_subpop = 0
    gen byte keep_cohort = 0

    foreach m of local mds {
        foreach d of local dates_`m' {
            quietly replace avail_subpop = ///
                inrange(date, `d' - `lookback', `d' - 1) & ///
                mode2 == `m' & area_s == "WGOM"

            * Count observations and retain only outcomes with data.
            local active_vars
            local active_species
            foreach s of local species {
                quietly count if avail_subpop & ///
                    !missing(wp_int, catch_`s') & wp_int > 0
                local n_`s' = r(N)
                if r(N) > 0 {
                    local active_vars `active_vars' catch_`s'
                    local active_species `active_species' `s'
                }
            }

            * Find the year-wave cohorts represented in this date window.
            quietly levelsof survey_cohort if avail_subpop, local(cohorts)
            quietly replace keep_cohort = 0
            foreach c of local cohorts {
                quietly replace keep_cohort = 1 if survey_cohort == `c'
            }

            local rc = 2000
            if "`active_vars'" != "" & "`cohorts'" != "" {
                preserve
                    keep if keep_cohort
                    capture quietly svy, subpop(avail_subpop): ///
                        mean `active_vars'
                    local rc = _rc

                    if `rc' == 1 {
                        di as error "Interrupted; stopping the availability loop."
                        exit 1
                    }

                    foreach s of local species {
                        local mu = .
                        local se = .
                        local n = `n_`s''

                        if `n' > 0 & `rc' == 0 {
                            local mu = _b[catch_`s']
                            local se = _se[catch_`s']
                        }

                        post `post_avail' (`d') (`m') ("`s'") ///
                            ("catch") (`mu') (`se') (`n')
                    }
                restore
            }
            else {
                foreach s of local species {
                    local n = `n_`s''
                    post `post_avail' (`d') (`m') ("`s'") ///
                        ("catch") (.) (.) (`n')
                }
            }
        }
    }
}

postclose `post_avail'
use `availability_full', clear
format date %td

reshape wide availability availability_se availability_n, ///
    i(date mode species) j(metric) string

gen mode1="fh" if mode==1
replace mode1="pr" if mode==2
drop mode	
rename availabilitycatch catch_avail_14d
*rename availabilitysqrt_catch   sqrt_catch_avail_14d
*rename availabilityharvest harvest_avail_14d
*rename availabilityrelease release_avail_14d

rename availability_secatch catch_avail_se
*rename availability_sesqrt_catch sqrt_catch_avail_se
*rename availability_seharvest harvest_avail_se
*rename availability_serelease release_avail_se

rename availability_ncatch catch_avail_n
*rename availability_nsqrt_catch  sqrt_catch_avail_n
*rename availability_nharvest harvest_avail_n
*rename availability_nrelease release_avail_n

rename species alt_name
format date %td
order  date mode alt_name catch_avail_14d  

isid  date mode alt_name

compress

rename catch_avail_se catch_avail_14d_se
rename catch_avail_n catch_avail_14d_n

/*
rename harvest_avail_se harvest_avail_14d_se
rename harvest_avail_n harvest_avail_14d_n

rename release_avail_se release_avail_14d_se
rename release_avail_n release_avail_14d_n

rename availabilityclaim claim_avail_14d
rename availability_seclaim claim_avail_14d_se
rename availability_nclaim claim_avail_14d_n
*/

save "$output_dir/availability_mode.dta", replace



u "$output_dir/availability_mode.dta", clear 
replace mode1 = subinstr(lower(mode1), " ", "", .)

replace alt_name="littletunnybonito" if alt_name=="littletunny_bonito"
gen panel_var=alt_name+"_"+mode1

encode panel_var, gen(panel_var2)
xtset panel_var2 date
tsfill, full 

decode panel_var2, gen(panel_var3)
split panel_var3, parse(_)
drop mode1 alt_name panel_var panel_var2 panel_var3 
rename panel_var31 alt_name
rename panel_var32 mode1
sort date alt_name mode1
replace alt_name="littletunny_bonito" if alt_name=="littletunnybonito"

gen byte mode2=cond(mode1=="fh",1,cond(mode1=="pr",2,.))

save "$output_dir/availability_mode.dta", replace
