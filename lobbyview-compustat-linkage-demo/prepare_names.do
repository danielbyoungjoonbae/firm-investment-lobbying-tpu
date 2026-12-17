*** Initiate ***
clear all
set more off

* Prepare the unique Compustat company names and GVKEYs.
import delimited "compustat_annual_synthetic.csv", clear stringcols(1) varnames(1)
keep gvkey conm
duplicates drop
isid gvkey
tempfile list_compustat
save `list_compustat'

use "outputs/lobby_master.dta", clear
keep gvkey client_name
duplicates drop
sort gvkey client_name
tostring gvkey, replace format(%06.0f)
replace gvkey = string(-_n) if gvkey == "."
merge 1:1 gvkey using `list_compustat'

* For each firm only in LobbyView, find its equivalent in Compustat.
* The names already connected by GVKEY stay out of the name match.
drop if _merge == 3
gen source = "Lobbying" if _merge == 1
replace source = "Compustat" if _merge == 2

gen company_name = client_name if _merge == 1
replace company_name = conm if _merge == 2

gen company_name_clean = upper(strtrim(company_name))
replace company_name_clean = ustrregexra(company_name_clean, "[[:punct:]]", " ")
replace company_name_clean = ustrregexra(company_name_clean, "\b(INC|INCORPORATED|CORP|CORPORATION|LLC|LTD|LIMITED)\b", "")
replace company_name_clean = itrim(strtrim(company_name_clean))

keep gvkey source company_name company_name_clean
sort source company_name gvkey
export delimited using "outputs/name_inputs.csv", replace
