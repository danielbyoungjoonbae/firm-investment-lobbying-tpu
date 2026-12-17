***Initiate***
	clear all
	macro drop _all
	set more off


* Not using bills, issues, network (many of the information provided there overlaps with what we have here, don't need their unique info)

// Clients
clear
import delimited "clients.csv", varnames(1)
	/*
	lob_id
	gvkey
	bvdid
	naics
	client_name
	*/
	tempfile client
	save `client'


// Reports
clear
import delimited "reports.csv", varnames(1)
	/*
	report_uuid
	lob_id
	registrant_id
	registrant_name
	filing_year
	filing_period_code
	amount
	is_no_activity
	is_self_filer
	is_amendment
	filing_url
	*/
	tempfile reports
	save `reports'


// Issue Text Codebook
clear
import delimited "outputs/issue_text_clean.csv", varnames(1)
	/*
	report_uuid
	general_issue_code
	issue_ordinal_position
	bill_id_agg
	issue_text
	*/
	tempfile issue_text
	save `issue_text'


use `client', clear
	merge 1:m lob_id using `reports'
		keep if _merge == 3
		drop _merge
	merge 1:m report_uuid using `issue_text'
		// _merge == 1: reports missing details about the report (issue code, text)
		// _merge == 2: reports missing detail on when/who filed
		// Keep observations that have both report and issue details.
	keep if _merge == 3
		drop _merge
	gen period = string(filing_year) + filing_period_code
	save "outputs/lobby_master.dta", replace
