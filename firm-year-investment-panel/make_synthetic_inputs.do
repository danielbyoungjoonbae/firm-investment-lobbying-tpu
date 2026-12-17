version 17.0

capture mkdir "outputs"
capture mkdir "outputs/inputs"

************************************************************
* Synthetic quarterly financial data
************************************************************

clear
set obs 7
gen str6 gvkey = "99" + string(_n, "%04.0f")
gen str24 conm = word("Alder Bracken Cedar Dogwood Elm Fir Ginkgo", _n) + " Example Co."
gen str6 naics = cond(_n <= 4, "333310", "423840")
gen byte fyr = cond(gvkey == "990003", 6, 12)

expand 80
bysort gvkey: gen calendar_q = yq(2000, 1) + _n - 1
gen year = year(dofq(calendar_q))
gen byte calendar_quarter = quarter(dofq(calendar_q))
drop if gvkey == "990007" & year < 2016

* One firm closes its fiscal year in June.
gen fiscal_y = year + (fyr == 6 & calendar_quarter >= 3)
gen byte fiscal_quarter = cond(fyr == 6, mod(calendar_quarter + 1, 4) + 1, calendar_quarter)
gen str6 datacqtr = string(year) + "Q" + string(calendar_quarter)
gen str6 datafqtr = string(fiscal_y) + "Q" + string(fiscal_quarter)
gen datadate = dofq(calendar_q + 1) - 1
format datadate %td

* Baseline CAPX is 10 per year on assets of 100.
gen double capx_quarter = 2.5
replace capx_quarter = 9    if gvkey == "990001" & year == 2017
replace capx_quarter = 6.25 if gvkey == "990002" & year == 2017
replace capx_quarter = 4    if gvkey == "990003" & year == 2017
replace capx_quarter = 3.5  if gvkey == "990004" & year == 2017
replace capx_quarter = 9    if gvkey == "990007" & year == 2017
bysort gvkey fiscal_y (calendar_q): gen double capxy = sum(capx_quarter)
bysort gvkey fiscal_y (calendar_q): gen double oancfy = sum(2 + calendar_quarter / 4)

gen double atq = 100
gen double ceqq = 58
gen double cheq = 12 + calendar_quarter
gen double dlcq = 6
gen double dlttq = 22
gen double prccq = 5
gen double cshoq = 15
gen double ppentq = 44
gen double revtq = 23 + (year - 2000) / 2 + calendar_quarter
gen double saleq = revtq - 1
gen double cogsq = revtq * .6
gen double dvpsxq = cond(calendar_quarter == 4, .2, 0)

* Exercise missing totals, quarter gaps, carry-forward, and duplicate cleanup.
replace capxy = . if gvkey == "990006" & year == 2017
drop if gvkey == "990005" & datacqtr == "2018Q2"
replace naics = "" if gvkey == "990001" & datacqtr == "2017Q4"
replace conm = "" if gvkey == "990001" & datacqtr == "2017Q4"
expand 2 if gvkey == "990004" & datacqtr == "2017Q2", generate(duplicate)
replace capxy = . if duplicate
replace atq = . if duplicate

keep gvkey conm datadate fyr datacqtr datafqtr naics capxy oancfy ///
    atq ceqq cheq dlcq dlttq prccq cshoq ppentq revtq saleq cogsq dvpsxq
sort gvkey datadate
save "outputs/inputs/quarter.dta", replace

************************************************************
* Synthetic matched lobbying issue rows
************************************************************

clear
input str6 gvkey str6 period str3 general_issue_code
"990001" "2016Q4" "MAN"
"990001" "2017Q1" "TRD"
"990001" "2017Q1" "MAN"
"990002" "2017Q2" "MAN"
"990003" "2017Q2" "TAR"
"990004" "2018Q1" "TRD"
"990007" "2017Q2" "MAN"
"999999" "2017Q1" "TRD"
end
save "outputs/inputs/lobby_master_filtered.dta", replace

************************************************************
* Synthetic annual employment, in thousands
************************************************************

clear
input str6 gvkey str10 reporting_date str4 indfmt double emp
"990001" "2016-12-31" "INDL" .9
"990001" "2017-06-30" "INDL" 1.0
"990001" "2017-12-31" "INDL" 1.2
"990002" "2017-03-31" "INDL" .8
"990002" "2017-12-31" "INDL" .
"990003" "2017-06-30" "INDL" 2.1
"990003" "2017-12-31" "FS"   9.9
"990005" "2017-12-31" "INDL" .6
"999999" "2017-12-31" "INDL" 3.2
end
gen datadate = daily(reporting_date, "YMD")
format datadate %td
drop reporting_date
save "outputs/inputs/annual_emp.dta", replace
