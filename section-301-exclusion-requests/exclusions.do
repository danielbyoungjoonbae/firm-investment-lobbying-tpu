version 17.0
clear all
set more off

foreach pkg in ftools reghdfe esttab {
    capture which `pkg'
    if _rc {
        display as error "Install ftools, reghdfe, and estout before running this workflow."
        exit 199
    }
}

do make_synthetic_inputs.do

************************************************************
* Export one row per approval specification for review
************************************************************

program define post_approval_models
    syntax, Sample(string) Handle(name)
    forvalues model = 1/6 {
        quietly estimates restore m`model'
        local term = cond(`model' <= 3, "lobby_2017", "lobby_first_2018")
        local product_fe = word("HS2 HS4 HS6", mod(`model' - 1, 3) + 1)
        post `handle' ("`sample'") ("`term'") ("`product_fe'") ///
            (e(N)) (_b[`term']) (_se[`term']) (e(r2))
    }
end

tempfile approval_table
tempname approval_results
postfile `approval_results' str16 sample str20 regressor str3 product_fe ///
    long observations double coefficient std_error r_squared using `approval_table'

import excel "outputs/inputs/firm_name_match_lobbyview_s301.xlsx", sheet("exact") firstrow clear
	keep CompanyName client_name
	ren CompanyName CompanynamefromSection301
	ren client_name CompanynamefromLobbyView
	tempfile perfect_match_firms
	save `perfect_match_firms'

// Format here for fuzzy matches is similar to that of lobbyview-compustat concordance
* 1) Accepted by both agents
import excel "outputs/inputs/lobbyview_section301_results_seven_sheets.xlsx", sheet("Both ACCEPT") firstrow clear
	count
	count if !missing(Handcheck) // Should be same as count above
	local total = r(N)
	tab Handcheck // make sure only o and x
	count if Handcheck == "o"
	display "Share: " %6.2f (100 * r(N) / `total') "%"

	keep if Handcheck == "o"
	keep CompanynamefromLobbyView CompanynamefromSection301

	tempfile match_1
	save `match_1'

* 2) Rejected by both agents
import excel "outputs/inputs/lobbyview_section301_results_seven_sheets.xlsx", sheet("Both REJECT") firstrow clear
	count
	count if !missing(Handcheck) // Should be same as count above
	local total = r(N)
	tab Handcheck // make sure only o and x
	count if Handcheck == "o"
	display "Share: " %6.2f (100 * r(N) / `total') "%"

	keep if Handcheck == "o"
	keep CompanynamefromLobbyView CompanynamefromSection301

	tempfile match_2
	save `match_2'

* 3) Accepted by one, Reviewed by other
import excel "outputs/inputs/lobbyview_section301_results_seven_sheets.xlsx", sheet("ACCEPT and REVIEW") firstrow clear
	count
	count if !missing(Handcheck) // Should be same as count above
	local total = r(N)
	tab Handcheck // make sure only o and x
	count if Handcheck == "o"
	display "Share: " %6.2f (100 * r(N) / `total') "%"

	keep if Handcheck == "o"
	keep CompanynamefromLobbyView CompanynamefromSection301

	tempfile match_3
	save `match_3'

* 4) Accepted by one, Rejected by other
import excel "outputs/inputs/lobbyview_section301_results_seven_sheets.xlsx", sheet("ACCEPT and REJECT") firstrow clear
	count
	count if !missing(Handcheck) // Should be same as count above
	local total = r(N)
	tab Handcheck // make sure only o and x
	count if Handcheck == "o"
	display "Share: " %6.2f (100 * r(N) / `total') "%"

	keep if Handcheck == "o"
	keep CompanynamefromLobbyView CompanynamefromSection301

	tempfile match_4
	save `match_4'

* 5) Reviewed by one, Rejected by other
import excel "outputs/inputs/lobbyview_section301_results_seven_sheets.xlsx", sheet("REVIEW and REJECT") firstrow clear
	count
	count if !missing(Handcheck) // Should be same as count above
	local total = r(N)
	tab Handcheck // make sure only o and x
	count if Handcheck == "o"
	display "Share: " %6.2f (100 * r(N) / `total') "%"

	keep if Handcheck == "o"
	keep CompanynamefromLobbyView CompanynamefromSection301

	tempfile match_5
	save `match_5'

* 6) Reviewed by both
import excel "outputs/inputs/lobbyview_section301_results_seven_sheets.xlsx", sheet("Both REVIEW") firstrow clear
	count
	count if !missing(Handcheck) // Should be same as count above
	local total = r(N)
	tab Handcheck // make sure only o and x
	count if Handcheck == "o"
	display "Share: " %6.2f (100 * r(N) / `total') "%"

	keep if Handcheck == "o"
	keep CompanynamefromLobbyView CompanynamefromSection301

	tempfile match_6
	save `match_6'

* 7) Error by an agent
import excel "outputs/inputs/lobbyview_section301_results_seven_sheets.xlsx", sheet("Errors") firstrow clear
	count
	count if !missing(Handcheck) // Should be same as count above
	local total = r(N)
	tab Handcheck // make sure only o and x
	count if Handcheck == "o"
	display "Share: " %6.2f (100 * r(N) / `total') "%"

	keep if Handcheck == "o"
	keep CompanynamefromLobbyView CompanynamefromSection301

	tempfile match_7
	save `match_7'

use `perfect_match_firms', clear
	append using `match_1'
	append using `match_2'
	append using `match_3'
	append using `match_4'
	append using `match_5'
	append using `match_6'
	append using `match_7'
	keep CompanynamefromLobbyView
	ren CompanynamefromLobbyView client_name
	duplicates drop
	tempfile s301_firms_in_lobbyview
	save `s301_firms_in_lobbyview'

// Get periods of lobbying for s301 firms mentioned in lobbyview
use "outputs/inputs/lobby_master_filtered.dta", clear
	merge n:1 client_name using `s301_firms_in_lobbyview'
		keep if _merge == 3
		drop _merge
	keep period client_name
	sort period

	gen lobby = 1
	replace period = lower(period)

	collapse (max) lobby, by(client_name period)
	duplicates tag client_name period, gen(dup)
	tab dup //want all zero
	drop dup

	reshape wide lobby, i(client_name) j(period) string

	foreach var of varlist lobby* {
		local newname = subinstr("`var'", "lobby", "lobby_", 1)
		rename `var' `newname'
	}

	foreach var of varlist lobby_* {
		replace `var' = 0 if missing(`var')
	}

	order client_name
	ren client_name CompanynamefromLobbyView
	tempfile s301_firm_lobby_period
	save `s301_firm_lobby_period'

use `perfect_match_firms', clear
	append using `match_1'
	append using `match_2'
	append using `match_3'
	append using `match_4'
	append using `match_5'
	append using `match_6'
	append using `match_7'
	merge n:1 CompanynamefromLobbyView using `s301_firm_lobby_period'
		drop _merge
	foreach var of varlist lobby_* {
		replace `var' = 0 if missing(`var')
	}
	// Firms with a name match have 1 for periods they lobbied in and 0 otherwise.
	// Applicants without a name match receive zeros after the request merge.
	keep CompanynamefromSection301 lobby*
	ren CompanynamefromSection301 CompanyName
	duplicates tag CompanyName, gen(dup)
	tab dup
	collapse (max) lobby*, by(CompanyName) // Few S301 firms got matched to different names in lobbyview (but same firm)
	tempfile full_lobbying
	save `full_lobbying'

import excel "outputs/inputs/List-1-Exclusion-Requests.xlsx", sheet("Sheet1") firstrow clear
	gen list_1 	= 1
	gen list_2 	= 0
	gen list_3 	= 0
	gen list_4a = 0
	tostring HTS, replace format(%010.0f)
	tostring BECCode, replace format(%3.0f)
	tempfile list_1
	save `list_1'

import excel "outputs/inputs/List-2-Exclusion-Requests.xlsx", sheet("Sheet1") firstrow clear
	gen list_1 	= 0
	gen list_2 	= 1
	gen list_3 	= 0
	gen list_4a = 0
	tostring HTS, replace format(%010.0f)
	tostring BECCode, replace format(%3.0f)
	tempfile list_2
	save `list_2'

import excel "outputs/inputs/List-3-Exclusion-Requests.xlsx", sheet("Sheet1") firstrow clear
	gen list_1 	= 0
	gen list_2 	= 0
	gen list_3 	= 1
	gen list_4a = 0
	ren Company CompanyName
	tempfile list_3
	save `list_3'

import excel "outputs/inputs/List-4A-Exclusion-Requests.xlsx", sheet("Sheet1") firstrow clear
	gen list_1 	= 0
	gen list_2 	= 0
	gen list_3 	= 0
	gen list_4a = 1
	ren Company CompanyName
	tempfile list_4a
	save `list_4a'

use `list_1'
	append using `list_2'
	append using `list_3'
	append using `list_4a'
	replace CompanyName = strtrim(CompanyName)
	merge n:1 CompanyName using `full_lobbying', keep(master match)
		tab _merge
		drop _merge
	foreach var of varlist lobby_* {
		replace `var' = 0 if missing(`var')
	}

// Now regressions: all goods
	// The intermediate-only sample is constructed after the all-goods specifications.

	foreach year of numlist 2008/2023 {
        * An absent year has no matched filing rows in any quarter.
        capture unab quarters : lobby_`year'q*
        if _rc {
            gen byte lobby_`year' = 0
        }
        else {
            egen lobby_`year' = rowmax(lobby_`year'q*)
        }
    }

	gen lobby_first_2018 = 	(lobby_2017 == 0 & ///
							 lobby_2018 == 1)

	sum Approved if list_4a == 0
	sum Approved if lobby_2017 == 1 & list_4a == 0
	sum Approved if lobby_first_2018 == 1 & list_4a == 0

	gen HS2 = substr(HTS, 1, 2)
	gen HS4 = substr(HTS, 1, 4)
	gen HS6 = substr(HTS, 1, 6)

	encode HS2, gen(hs2_id)
	encode HS4, gen(hs4_id)
	encode HS6, gen(hs6_id)
	egen firm_id = group(CompanyName)

    * Save one observation per exclusion request.
    isid RequestID
    assert strlen(HTS) == 10
    assert inlist(Approved, 0, 1)
    assert list_1 + list_2 + list_3 + list_4a == 1
    sort RequestID
    save "outputs/exclusion_requests.dta", replace

	* Firm fixed effects only
	reghdfe Approved, absorb(firm_id)
	scalar r2_firm = e(r2)

	* Product fixed effects only
	reghdfe Approved, absorb(hs6_id)
	scalar r2_product = e(r2)

	* Both firm and product fixed effects
	reghdfe Approved, absorb(firm_id hs6_id)
	scalar r2_both = e(r2)

	display "Firm FE R2: " r2_firm
	display "Product FE R2: " r2_product
	display "Both FE R2: " r2_both

	* Format R-squared values
	local firm    : display %6.3f r2_firm
	local product : display %6.3f r2_product
	local both    : display %6.3f r2_both

	* Export LaTeX table
	file open tex using "outputs/fe_r2_comparison.tex", write replace

	file write tex "\begin{tabular}{lc}" _n
	file write tex "\toprule" _n
	file write tex "Fixed Effects & R-squared \\" _n
	file write tex "\midrule" _n
	file write tex "Firm FE & `firm' \\" _n
	file write tex "Product (HS6) FE & `product' \\" _n
	file write tex "Firm + Product FE & `both' \\" _n
	file write tex "\bottomrule" _n
	file write tex "\end{tabular}" _n

	file close tex

* 2017 Lobbying
eststo clear

eststo m1: reghdfe Approved lobby_2017 if list_4a == 0, ///
    absorb(hs2_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "Yes"
estadd local HS4 "No"
estadd local HS6 "No"

eststo m2: reghdfe Approved lobby_2017 if list_4a == 0, ///
    absorb(hs4_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "No"
estadd local HS4 "Yes"
estadd local HS6 "No"

eststo m3: reghdfe Approved lobby_2017 if list_4a == 0, ///
    absorb(hs6_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "No"
estadd local HS4 "No"
estadd local HS6 "Yes"

* First-time 2018 Lobbying
eststo m4: reghdfe Approved lobby_first_2018 if list_4a == 0, ///
    absorb(hs2_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "Yes"
estadd local HS4 "No"
estadd local HS6 "No"

eststo m5: reghdfe Approved lobby_first_2018 if list_4a == 0, ///
    absorb(hs4_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "No"
estadd local HS4 "Yes"
estadd local HS6 "No"

eststo m6: reghdfe Approved lobby_first_2018 if list_4a == 0, ///
    absorb(hs6_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "No"
estadd local HS4 "No"
estadd local HS6 "Yes"

* Export combined LaTeX table
esttab m1 m2 m3 m4 m5 m6 using ///
    "outputs/lobby_approval.tex", replace ///
    booktabs ///
    b(%9.3f) se(%9.3f) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    keep(lobby_2017 lobby_first_2018) ///
    order(lobby_2017 lobby_first_2018) ///
    coeflabels( ///
        lobby_2017 "Lobbied in 2017" ///
        lobby_first_2018 "Lobbied in 2018 but not in 2017" ///
    ) ///
    mgroups("2017 Lobbying" "First-time 2018 Lobbying", ///
        pattern(1 0 0 1 0 0) ///
        prefix(\multicolumn{@span}{c}{) suffix(}) ///
        span erepeat(\cmidrule(lr){@span})) ///
    stats(HS2 HS4 HS6 N r2, ///
        labels("HS2 FE" "HS4 FE" "HS6 FE" ///
               "Observations" "R-squared") ///
        fmt(%s %s %s %9.0fc %9.3f)) ///
    nomtitles nonumbers ///
    prehead("\begin{tabular*}{\textwidth}{@{\extracolsep{\fill}}l*{6}{c}@{}}" ///
            "\toprule" ///
            " & \multicolumn{6}{c}{Dependent variable: Exclusion Approved} \\" ///
            "\cmidrule(lr){2-7}") ///
    postfoot("\bottomrule" ///
        "\end{tabular*}") ///
    addnotes("All specifications exclude List 4A." ///
             "Standard errors are two-way clustered by firm and HS6 product.")

post_approval_models, sample("All goods") handle(`approval_results')

// Now regressions: only intermediates
keep if BECDesription == "Intermediate" // ONLY intermediates!

	sum Approved if list_4a == 0
	sum Approved if lobby_2017 == 1 & list_4a == 0
	sum Approved if lobby_first_2018 == 1 & list_4a == 0

	* Firm fixed effects only
	reghdfe Approved, absorb(firm_id)
	scalar r2_firm = e(r2)

	* Product fixed effects only
	reghdfe Approved, absorb(hs6_id)
	scalar r2_product = e(r2)

	* Both firm and product fixed effects
	reghdfe Approved, absorb(firm_id hs6_id)
	scalar r2_both = e(r2)

	display "Firm FE R2: " r2_firm
	display "Product FE R2: " r2_product
	display "Both FE R2: " r2_both

	* Format R-squared values
	local firm    : display %6.3f r2_firm
	local product : display %6.3f r2_product
	local both    : display %6.3f r2_both

	* Export LaTeX table
	file open tex using "outputs/fe_r2_comparison_int.tex", write replace

	file write tex "\begin{tabular}{lc}" _n
	file write tex "\toprule" _n
	file write tex "Fixed Effects & R-squared \\" _n
	file write tex "\midrule" _n
	file write tex "Firm FE & `firm' \\" _n
	file write tex "Product (HS6) FE & `product' \\" _n
	file write tex "Firm + Product FE & `both' \\" _n
	file write tex "\bottomrule" _n
	file write tex "\end{tabular}" _n

	file close tex

* 2017 Lobbying
eststo clear

eststo m1: reghdfe Approved lobby_2017 if list_4a == 0, ///
    absorb(hs2_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "Yes"
estadd local HS4 "No"
estadd local HS6 "No"

eststo m2: reghdfe Approved lobby_2017 if list_4a == 0, ///
    absorb(hs4_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "No"
estadd local HS4 "Yes"
estadd local HS6 "No"

eststo m3: reghdfe Approved lobby_2017 if list_4a == 0, ///
    absorb(hs6_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "No"
estadd local HS4 "No"
estadd local HS6 "Yes"

* First-time 2018 Lobbying
eststo m4: reghdfe Approved lobby_first_2018 ///
    if list_4a == 0 & lobby_2017 == 0, ///
    absorb(hs2_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "Yes"
estadd local HS4 "No"
estadd local HS6 "No"

eststo m5: reghdfe Approved lobby_first_2018 ///
    if list_4a == 0 & lobby_2017 == 0, ///
    absorb(hs4_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "No"
estadd local HS4 "Yes"
estadd local HS6 "No"

eststo m6: reghdfe Approved lobby_first_2018 ///
    if list_4a == 0 & lobby_2017 == 0, ///
    absorb(hs6_id) ///
    vce(cluster firm_id hs6_id)
estadd local HS2 "No"
estadd local HS4 "No"
estadd local HS6 "Yes"

* Export combined LaTeX table
esttab m1 m2 m3 m4 m5 m6 using ///
    "outputs/lobby_approval_int.tex", replace ///
    booktabs ///
    b(%9.3f) se(%9.3f) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    keep(lobby_2017 lobby_first_2018) ///
    order(lobby_2017 lobby_first_2018) ///
    coeflabels( ///
        lobby_2017 "Lobbied in 2017" ///
        lobby_first_2018 "Lobby in 2018 but not in 2017" ///
    ) ///
    mgroups("2017 Lobbying" "First-time 2018 Lobbying", ///
        pattern(1 0 0 1 0 0) ///
        prefix(\multicolumn{@span}{c}{) suffix(}) ///
        span erepeat(\cmidrule(lr){@span})) ///
    stats(HS2 HS4 HS6 N r2, ///
        labels("HS2 FE" "HS4 FE" "HS6 FE" ///
               "Observations" "R-squared") ///
        fmt(%s %s %s %9.0fc %9.3f)) ///
    nomtitles nonumbers ///
    prehead("\begin{tabular*}{\textwidth}{@{\extracolsep{\fill}}l*{6}{c}@{}}" ///
            "\toprule" ///
            " & \multicolumn{6}{c}{Dependent variable: Exclusion Approved} \\" ///
            "\cmidrule(lr){2-7}") ///
    postfoot("\bottomrule" ///
        "\end{tabular*}") ///
    addnotes("All specifications exclude List 4A." ///
             "Standard errors are two-way clustered by firm and HS6 product.")

post_approval_models, sample("Intermediate") handle(`approval_results')
postclose `approval_results'

use `approval_table', clear
format coefficient std_error r_squared %10.6f
export delimited using "outputs/approval_models.csv", datafmt replace
