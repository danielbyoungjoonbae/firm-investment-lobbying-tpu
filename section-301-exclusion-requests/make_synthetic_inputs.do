version 17.0

capture mkdir "outputs"
capture mkdir "outputs/inputs"

************************************************************
* Synthetic applicants and the exact name matches
************************************************************

clear
set obs 49
gen applicant_id = _n
gen str32 CompanyName = "Synthetic Applicant " + string(applicant_id, "%02.0f")
gen str32 client_name = "Synthetic Lobby Client " + string(applicant_id, "%02.0f")
gen byte active_2017 = inlist(mod(applicant_id, 5), 0, 1) & !inrange(applicant_id, 29, 31)
gen byte active_2018 = inlist(mod(applicant_id, 5), 1, 2) & !inrange(applicant_id, 29, 31)

tempfile applicants
save `applicants'

keep if applicant_id <= 22 | applicant_id == 28 | applicant_id >= 31
keep CompanyName client_name
export excel using "outputs/inputs/firm_name_match_lobbyview_s301.xlsx", ///
    sheet("exact") firstrow(variables) replace

************************************************************
* Recorded fuzzy match decisions across the seven sheets
************************************************************

clear
input byte review_sheet int applicant_id byte alias str1 Handcheck
1 23 0 "o"
1  1 1 "o"
2 29 0 "x"
3 24 0 "o"
4 25 0 "o"
5 26 0 "o"
6 27 0 "o"
7 29 1 "x"
end

merge m:1 applicant_id using `applicants', keep(match) nogen
replace client_name = client_name + " Alias" if alias
rename client_name CompanynamefromLobbyView
rename CompanyName CompanynamefromSection301

local sheets `""Both ACCEPT" "Both REJECT" "ACCEPT and REVIEW" "ACCEPT and REJECT" "REVIEW and REJECT" "Both REVIEW" "Errors""'
forvalues i = 1/7 {
    local sheet : word `i' of `sheets'
    local mode = cond(`i' == 1, "replace", "sheetreplace")
    preserve
        keep if review_sheet == `i'
        keep CompanynamefromLobbyView CompanynamefromSection301 Handcheck
        export excel using "outputs/inputs/lobbyview_section301_results_seven_sheets.xlsx", ///
            sheet("`sheet'") firstrow(variables) `mode'
    restore
}

************************************************************
* Synthetic LobbyView filing rows
************************************************************

use `applicants', clear
expand 4
bysort applicant_id: gen filing = _n
gen str6 period = ""
replace period = "2017Q1" if filing == 1 & (active_2017 | inlist(applicant_id, 29, 31))
replace period = "2018Q2" if filing == 2 & (active_2018 | applicant_id == 29)
replace period = "2012Q3" if filing == 3 & applicant_id == 3
replace period = "2017Q1" if filing == 4 & applicant_id == 1
replace client_name = client_name + " Alias" if applicant_id == 1 & filing == 2
keep if period != ""
keep client_name period
save "outputs/inputs/lobby_master_filtered.dta", replace

************************************************************
* Four synthetic exclusion lists with the research layout
************************************************************

use `applicants', clear
drop if applicant_id == 31
expand 48
bysort applicant_id: gen product_id = _n

* Fictional codes span 8 chapters, 24 headings, and 48 HS6 products.
gen hs2 = 4 + 8 * floor((product_id - 1) / 6)
gen hs4 = 1 + mod(floor((product_id - 1) / 2), 3)
gen hs6 = 1 + mod(product_id - 1, 2)
gen double HTS = hs2 * 1e8 + hs4 * 1e6 + hs6 * 1e4 + 100

gen byte list = 1 + mod(applicant_id + product_id + floor((product_id - 1) / 2), 4)
gen str7 RequestID = "SYN" + string(_n, "%04.0f")
gen str16 BECDesription = cond(mod(product_id, 4) == 0, "Final", "Intermediate")
gen int BECCode = cond(BECDesription == "Intermediate", 220, 300)

* Generate approval outcomes with firm, product, and lobbying variation.
set seed 301
gen double approval_probability = .14 + .08 * active_2017 + .06 * (active_2018 & !active_2017) ///
    + .025 * mod(applicant_id * 17, 13) + .012 * mod(product_id * 11, 17) + .04 * (list == 4)
gen byte Approved = runiform() < approval_probability

replace CompanyName = " " + CompanyName + " " if applicant_id == 1 & list == 2

local lists List-1 List-2 List-3 List-4A
forvalues i = 1/4 {
    local list_name : word `i' of `lists'
    preserve
        keep if list == `i'
        keep RequestID CompanyName HTS BECCode BECDesription Approved
        if `i' >= 3 {
            rename CompanyName Company
            tostring HTS, replace format(%010.0f)
            tostring BECCode, replace format(%3.0f)
        }
        export excel using "outputs/inputs/`list_name'-Exclusion-Requests.xlsx", ///
            sheet("Sheet1") firstrow(variables) replace
    restore
}
