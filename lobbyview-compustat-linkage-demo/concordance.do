*** Initiate ***
clear all
set more off

* Read the recorded decisions and verify that they refer to fuzzy candidates.
import delimited "handcheck_synthetic.csv", clear varnames(1)
assert inlist(handcheck, "o", "x", "review")
keep company_name_lobby company_name_comp handcheck
isid company_name_lobby company_name_comp
tempfile handcheck
save `handcheck'

import delimited "outputs/fuzzy_candidates.csv", clear stringcols(2 4) varnames(1)
merge 1:1 company_name_lobby company_name_comp using `handcheck', assert(master match)
keep if handcheck == "o"
keep company_name_lobby gvkey_lobby company_name_comp gvkey_comp
gen link_method = "reviewed_fuzzy"
tempfile fuzzy_handcheck_gvkey
save `fuzzy_handcheck_gvkey'

* Combine exact and verified fuzzy pairs that initially failed the GVKEY merge.
import delimited "outputs/exact_matches.csv", clear stringcols(2 4) varnames(1)
drop company_name_clean
gen link_method = "exact_name"
append using `fuzzy_handcheck_gvkey'

* Resolve duplicate lobbying names before applying the concordance.
* The synthetic handcheck approves only one candidate per name.
isid company_name_lobby
rename company_name_lobby client_name
keep client_name gvkey_comp link_method
tempfile all_match
save `all_match'

import delimited "compustat_annual_synthetic.csv", clear stringcols(1) varnames(1)
keep gvkey
duplicates drop
tempfile gvkey_of_int
save `gvkey_of_int'

use "outputs/lobby_master.dta", clear
tostring gvkey, replace format(%06.0f)
replace gvkey = "" if gvkey == "."
clonevar gvkey_original = gvkey
merge m:1 client_name using `all_match', assert(master match)
replace gvkey = gvkey_comp if _merge == 3
drop _merge gvkey_comp

* Keep the original or updated GVKEYs that occur in the Compustat reference set.
merge m:1 gvkey using `gvkey_of_int', keep(master match)
replace link_method = "existing_gvkey" if _merge == 3 & missing(link_method)
replace link_method = "unresolved" if _merge == 1
gen byte linked = _merge == 3
drop _merge

preserve
    keep lob_id client_name gvkey_original gvkey link_method linked
    duplicates drop
    replace gvkey = "" if !linked
    isid lob_id
    sort lob_id
    export delimited using "outputs/final_crosswalk.csv", replace
restore

keep if linked
drop linked
save "outputs/lobby_master_filtered.dta", replace
