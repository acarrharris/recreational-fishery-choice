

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


*keep if inlist(state, "ME", "NH", "MA", "RI")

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

gen byte mode2=cond(mode1=="fh",1,cond(mode1=="pr",2,.))

drop mode_asg mode_f mode_fx mode2001
destring area_x, replace

*If prim1_common not specified, but prim2_common is specified, replace prim1_common with prim2_common
replace prim1_common=prim2_common if prim1_common=="" & prim2_common!=""
replace prim1_common="stripedbass" if (prim1_common=="atlanticmackerel" & prim2_common=="stripedbass")
replace prim1_common="redpolshakecusk" if inlist(prim1_common,"acadianredfish", "pollock", "silverhake", "cusk")	
replace prim1_common="littletunny_bonito" if inlist(prim1_common, "littletunny", "atlanticbonito")		   

* Compute total trip expenditure
* Note only aggregate expense categories that DO NOT depend on trip outcomes, i.e., exclude fish processing fees 
* Also exlude costs in the "other" category (oth_exp)  

* all categories: 							 
*afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp bfuelexp brentexp guideexp crewexp procexp feesexp giftsexp othexp

*remove fish processing and "other": 
*afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp bfuelexp brentexp guideexp crewexp               feesexp giftsexp 

mvencode afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp bfuelexp brentexp guideexp crewexp procexp feesexp giftsexp othexp, mv(0) override
egen cost=rowtotal(afuelexp arentexp ptransexp lodgexp grocexp restexp baitexp iceexp parkexp bfuelexp brentexp guideexp crewexp               feesexp giftsexp)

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


*drop if year==2011
* indicators for the subsample of interest 

* "other" species in the for-hire model
replace  prim1_common="other" if (!inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") & ///
                    !inlist(prim1_common, "blueshark", "haddock", "scup") & ///
                    !inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder")  & ///
					!inlist(prim1_common,  "shortfinmako", "redpolshakecusk"))
					
					
gen byte in_sample = (inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(prim1_common, "blueshark", "haddock",  "scup") | ///
                    inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder") | ///
					inlist(prim1_common,  "shortfinmako", "redpolshakecusk")) & inlist(mode1, "pr", "fh") 



gen byte in_sample_cost_other = (inlist(prim1_common, "littletunny_bonito", "atlanticcod", "atlanticmackerel", "blackseabass", "bluefintuna", "bluefish") | ///
                    inlist(prim1_common, "blueshark", "haddock",  "scup") | ///
                    inlist(prim1_common, "stripedbass", "summerflounder", "tautog", "winterflounder", "other")| ///
					inlist(prim1_common,  "shortfinmako", "redpolshakecusk")) & inlist(mode1, "pr", "fh") & cost>0
		
gen byte in_sample_cost_fh =  (inlist(prim1_common, "stripedbass","haddock","atlanticcod","bluefintuna","atlanticmackerel") |  ///
											   inlist(prim1_common,"bluefish","winterflounder","blackseabass") | ///
											   inlist(prim1_common,"blueshark","tautog","shortfinmako", "redpolshakecusk")) & cost>0 & inlist(mode1, "fh")
		
gen byte in_sample_cost_pr =  (inlist(prim1_common,"stripedbass","atlanticmackerel","bluefintuna","haddock","bluefish") | ///
											   inlist(prim1_common,"atlanticcod","winterflounder","tautog","blackseabass","summerflounder") | ///
											   inlist(prim1_common,"redpolshakecusk","scup","littletunny_bonito","blueshark")) & cost>0 & inlist(mode1, "pr")
											   
											   
replace var_id=strat_id if year==2011
svyset psu_id [pweight= sample_weight], strata(var_id) singleunit(certainty)

gen gom=1 if area_s=="WGOM"
replace gom=0 if area_s!="WGOM"

gen byte ME_NH_MA =1 if inlist(state, "ME", "NH", "MA")
mvencode ME, mv(0)
encode prim1_common, gen(primary_target)

gen byte ME_NH_MA_RI =1 if inlist(state, "ME", "NH", "MA", "RI")
mvencode ME_NH_MA_RI, mv(0)


/*
keep if in_sample_cost_fh==1 | in_sample_cost_pr==1
keep if merge_econ==3
gen tab=1
collapse (sum) tab, by(prim1_common mode1 ME_NH_MA gom)
drop if mode1=="sh"
*/

encode kod, gen(kod2)
tab prim1_common, gen(target_)

gen sub2=1 if (in_sample_cost_fh==1 | in_sample_cost_pr==1) & merge_econ==3
gen sub8=1 if (in_sample_cost_fh==1 | in_sample_cost_pr==1) & merge_econ==3 & gom==1


estimates clear 

* all states (ME-NY)
svy, subpop(if sub2==1): glm cost i.primary_target  i.primary_target#ib2.mode2 ib5.month i.kod2, family(gamma) link(log)
estimates store spec1

* all states (ME-NY), GoM dummy
svy, subpop(if sub2==1): glm cost i.primary_target i.primary_target#ib2.mode2 ib5.month i.kod2 i.gom, family(gamma) link(log) 
estimates store spec2

*ME-RI
svy, subpop(if sub2==1): glm cost i.primary_target  i.primary_target#ib2.mode2  ib5.month i.kod2 if ME_NH_MA_RI==1, family(gamma) link(log)
estimates store spec3

*ME-RI, GoM dummy
svy, subpop(if sub2==1):  glm cost i.primary_target  i.primary_target#ib2.mode2  ib5.month i.kod2 i.gom if ME_NH_MA_RI==1, family(gamma) link(log)
estimates store spec4

*ME-MA
svy, subpop(if sub2==1): glm cost i.primary_target  i.primary_target#ib2.mode2  ib5.month i.kod2 if ME_NH_MA==1, family(gamma) link(log)
estimates store spec5

*ME-MA, GoM dummy
svy, subpop(if sub2==1):  glm cost i.primary_target  i.primary_target#ib2.mode2  ib5.month i.kod2 i.gom if ME_NH_MA==1, family(gamma) link(log)
estimates store spec6

*GoM region only
svy, subpop(if sub8==1): glm cost i.primary_target  i.primary_target#ib2.mode2  ib5.month i.kod2, family(gamma) link(log)
estimates store spec7


esttab /*spec1 spec2 spec3 */spec4 /*spec5*/ spec6 spec7 using "$output_dir\cost_model_specs.rtf", ///
    replace noomitted rtf label b(3) se(3) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N ll, fmt(0 0) )  compress 

/*
gen sub2=1 if (in_sample_cost_fh==1 | in_sample_cost_pr==1) & merge_econ==3
gen sub8=1 if (in_sample_cost_fh==1 | in_sample_cost_pr==1) & merge_econ==3 & gom==1
*/
* preferred specification and sample	
svy, subpop(if sub2==1):  glm cost i.primary_target  i.primary_target#ib2.mode2  ib5.month i.kod2 i.gom if ME_NH_MA_RI==1, family(gamma) link(log)
	

estimates store cost_model
estimates save "$output_dir\trip_cost_model.ster", replace

preserve
keep if e(sample) & (in_sample_cost_fh==1 | in_sample_cost_pr==1) & merge_econ==3
rename prim1_common alt_name
contract alt_name mode1 mode2, freq(cost_cell_n)
isid alt_name mode2
save "$output_dir/trip_cost_mode_support.dta", replace
restore
			 
preserve
keep if e(sample) & (in_sample_cost_fh==1 | in_sample_cost_pr==1) & merge_econ==3
keep prim1_common primary_target
duplicates drop
rename prim1_common alt_name
isid primary_target
isid alt_name
save "$output_dir\trip_cost_species_codes.dta", replace
restore
