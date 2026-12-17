version 17.0
clear all
set more off

* Check the same winsorization dependency used by the research script.
capture which winsor2
if _rc {
    display as error "Install winsor2 in Stata with: ssc install winsor2"
    exit 199
}

do make_synthetic_inputs.do

**** CONSTRUCT ANNUAL (OCTOBER 19) ****

********************************************************************************
** 1) Prepare annual Compustat data
********************************************************************************

use "outputs/inputs/quarter.dta", clear

    ren datacqtr period
    drop if period == ""

    * Calendar-quarter identifier
    gen calendar_q = quarterly(period, "YQ")
    format calendar_q %tq
    drop if missing(calendar_q)
    drop if calendar_q < yq(2000, 1)

    * Remove duplicate observations with missing financial data
    duplicates tag gvkey calendar_q, gen(dups)
    tab dups

    list gvkey conm datadate fyr datafqtr period ///
        capxy atq if dups > 0, sepby(gvkey calendar_q)

    drop if dups > 0 & missing(capxy, atq)

    isid gvkey calendar_q

    * Declare quarterly panel
    egen firm_id = group(gvkey)
    xtset firm_id calendar_q

    * Extract fiscal year and fiscal quarter
    gen fiscal_y = real(substr(datafqtr, 1, 4))
    gen fiscal_quarter = real(substr(datafqtr, 6, 1))

    gen prev_fiscal_y = L.fiscal_y
    gen prev_fiscal_quarter = L.fiscal_quarter
    gen prev_fyr = L.fyr

    ************************************************************
    * Construct quarterly CAPX from fiscal-year cumulative CAPX
    ************************************************************

    gen capxq = .

    replace capxq = capxy if fiscal_quarter == 1

    replace capxq = capxy - L.capxy ///
        if inrange(fiscal_quarter, 2, 4) ///
        & fiscal_y == prev_fiscal_y ///
        & fiscal_quarter == prev_fiscal_quarter + 1 ///
        & fyr == prev_fyr ///
        & !missing(capxy, L.capxy)

    ************************************************************
    * Construct quarterly operating cash flow
    ************************************************************

    gen oancfq = .

    replace oancfq = oancfy if fiscal_quarter == 1

    replace oancfq = oancfy - L.oancfy ///
        if inrange(fiscal_quarter, 2, 4) ///
        & fiscal_y == prev_fiscal_y ///
        & fiscal_quarter == prev_fiscal_quarter + 1 ///
        & fyr == prev_fyr ///
        & !missing(oancfy, L.oancfy)

    ************************************************************
    * Construct calendar-year identifier
    ************************************************************

    gen year = year(dofq(calendar_q))

    * Quarterly dividend indicator
    gen div_q = (dvpsxq > 0 & !missing(dvpsxq))

    * Count available quarters
    gen quarter_count = 1

    ************************************************************
    * Preserve string variables separately
    ************************************************************

    preserve

        keep gvkey year calendar_q naics conm
        sort gvkey year calendar_q

        * Carry forward last nonmissing values within each year
        by gvkey year: replace naics = naics[_n-1] ///
            if missing(naics) & _n > 1

        by gvkey year: replace conm = conm[_n-1] ///
            if missing(conm) & _n > 1

        * Retain last quarterly observation of each calendar year
        by gvkey year: keep if _n == _N

        keep gvkey year naics conm
        isid gvkey year

        tempfile annual_strings
        save `annual_strings'

    restore

    ************************************************************
    * Aggregate quarterly numeric variables to annual variables
    ************************************************************

    sort gvkey calendar_q

    * Use a generic numeric format to avoid invalid %format
    foreach var of varlist atq ceqq cheq dlcq dlttq ///
        prccq cshoq ppentq {
        format `var' %15.4g
    }

    collapse ///
        (sum) ///
            capx = capxq ///
            oancf = oancfq ///
            revenue = revtq ///
            sales = saleq ///
            cogs = cogsq ///
            n_quarters = quarter_count ///
        (count) ///
            n_capx = capxq ///
            n_oancf = oancfq ///
            n_revenue = revtq ///
            n_sales = saleq ///
            n_cogs = cogsq ///
        (lastnm) ///
            atq ceqq cheq dlcq dlttq ///
            prccq cshoq ppentq ///
        (max) ///
            div = div_q, ///
        by(gvkey year)

    * Merge annual company names and NAICS back
    merge 1:1 gvkey year using `annual_strings', nogen

    * Prevent missing quarterly data from becoming zero annual totals
    replace capx    = . if n_capx == 0
    replace oancf   = . if n_oancf == 0
    replace revenue = . if n_revenue == 0
    replace sales   = . if n_sales == 0
    replace cogs    = . if n_cogs == 0

    ************************************************************
    * Declare annual panel
    ************************************************************

    isid gvkey year

    egen firm_id = group(gvkey)
    xtset firm_id year

    ************************************************************
    * Construct annual investment rate
    ************************************************************

    gen inv_rate = capx / L.atq if L.atq > 0

    winsor2 inv_rate, cuts(1 99) suffix(_w)

    * Historical median annual investment rate: 2000-2015
    bysort gvkey: egen median_inv_rate = median( ///
        cond(inrange(year, 2000, 2015) ///
        & inv_rate_w > 0 & !missing(inv_rate_w), ///
        inv_rate_w, .))

    * Productive investment indicator
    gen prod_inv = 0

    replace prod_inv = 1 if ///
        inv_rate > 3 * median_inv_rate ///
        & !missing(inv_rate, median_inv_rate)

    ************************************************************
    * Construct annual financial controls
    ************************************************************

    xtset firm_id year

    gen cash    = cheq / atq if atq > 0
    gen inv     = capx / atq if atq > 0
    gen lev     = (dlcq + dlttq) / atq if atq > 0
    gen ocf     = oancf / atq if atq > 0
    gen tobin_q = (atq - ceqq + prccq*cshoq) / atq if atq > 0
    gen sale_g  = (sales - L.sales) / L.sales if L.sales > 0
    gen size    = prccq * cshoq
    gen tang    = ppentq / atq if atq > 0

    * Annual regression controls
    gen CASH   = L.cash
    gen DIV    = L.div
    gen INV    = L.inv
    gen LEV    = L.lev
    gen OCF    = ocf
    gen Q      = L.tobin_q
    gen SALECH = L.sale_g
    gen SIZE   = ln(L.size) if L.size > 0
    gen TANG   = L.tang

    * Annual gross profit
    gen gross_profit = revenue - cogs ///
        if !missing(revenue, cogs)

    * Save annual Compustat data
    tempfile compustat_annual
    save `compustat_annual'


********************************************************************************
** 2) Prepare annual LobbyView data
********************************************************************************

use "outputs/inputs/lobby_master_filtered.dta", clear

    * Construct calendar year from period
    gen year = real(substr(period, 1, 4))

    drop if missing(year)
    drop if year < 2000
    drop if missing(gvkey) | gvkey == ""

    * Lobbying indicators
    gen lobby = 1
    gen trade_lobby = inlist(general_issue_code, "TRD", "TAR")

    ************************************************************
    * Aggregate lobbying indicators to firm-year level
    ************************************************************

    collapse ///
        (max) lobby trade_lobby, ///
        by(gvkey year)

    isid gvkey year

    tempfile lobby_annual
    save `lobby_annual'


********************************************************************************
** 3) Prepare annual employment data
********************************************************************************

use "outputs/inputs/annual_emp.dta", clear

    * Use industrial-format records to avoid duplicate reporting formats
    keep if indfmt == "INDL"
    drop if missing(gvkey) | missing(datadate)
    isid gvkey datadate

    * Align employment by reporting-date calendar year, not fiscal-year label
    gen year = year(datadate)

    * Keep the latest reporting date within each firm-calendar year
    * Retain missing employment if the latest report has no employment value
    bysort gvkey year (datadate): keep if _n == _N

    rename datadate emp_datadate
    keep gvkey year emp emp_datadate
    isid gvkey year

    tempfile employment_annual
    save `employment_annual'


********************************************************************************
** 4) Merge annual Compustat, LobbyView, and employment
********************************************************************************

use `compustat_annual', clear

    merge 1:1 gvkey year using `lobby_annual'

    tab _merge

    * Preserve Compustat as master dataset
    drop if _merge == 2

    * Zero lobbying for Compustat-only observations
    replace lobby = 0 if missing(lobby)
    replace trade_lobby = 0 if missing(trade_lobby)

    drop _merge

    * Add employment while preserving all annual Compustat observations
    merge 1:1 gvkey year using `employment_annual', keep(master match)
    tab _merge
    drop _merge

    ************************************************************
    * Industry identifiers
    ************************************************************

    gen naics2 = substr(naics, 1, 2)
    gen naics4 = substr(naics, 1, 4)

    egen naics2_id = group(naics2)
    egen naics4_id = group(naics4)

    ************************************************************
    * Final verification
    ************************************************************

    isid gvkey year
    xtset firm_id year

    tab year
    tab lobby trade_lobby

    * Save annual merged dataset
    save "outputs/merged_annual.dta", replace

    * Additionally save the twice-historical-median alternative
    preserve
        replace prod_inv = 0
        replace prod_inv = 1 if ///
            inv_rate > 2 * median_inv_rate ///
            & !missing(inv_rate, median_inv_rate)
        save "outputs/merged_annual_2x.dta", replace
        keep gvkey year prod_inv
        rename prod_inv prod_inv_2x
        tempfile thresholds_2x
        save `thresholds_2x'
    restore

    * Additionally save the 1.5-times-historical-median alternative
    preserve
        replace prod_inv = 0
        replace prod_inv = 1 if ///
            inv_rate > 1.5 * median_inv_rate ///
            & !missing(inv_rate, median_inv_rate)
        save "outputs/merged_annual_1.5x.dta", replace
        keep gvkey year prod_inv
        rename prod_inv prod_inv_1_5x
        tempfile thresholds_1_5x
        save `thresholds_1_5x'
    restore

************************************************************
* Compare investment thresholds on the same firm-years
************************************************************

preserve
    merge 1:1 gvkey year using `thresholds_2x', assert(match) nogen
    merge 1:1 gvkey year using `thresholds_1_5x', assert(match) nogen

    keep if year >= 2016
    gen eligible = !missing(inv_rate, median_inv_rate)

    collapse (count) firm_years = firm_id ///
        (sum) eligible_firm_years = eligible ///
              spikes_3x = prod_inv ///
              spikes_2x = prod_inv_2x ///
              spikes_1_5x = prod_inv_1_5x, by(year)

    export delimited using "outputs/investment_thresholds.csv", replace
restore
