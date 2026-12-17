# Section 301 Exclusion Requests

This Stata example links fictional exclusion requests to fictional LobbyView filings and reproduces the approval specifications in the Section 301 analysis for *Firm Lobbying and Investment Under Trade Policy Uncertainty*. The sample contains 2,304 requests for 48 applicants and 48 HS6 products across Lists 1, 2, 3, and 4A.

## Data sources

The research workflow uses the November 2021 workbooks for Lists 1, 2, 3, and 4A from the Mercatus Center’s QuantGov compilation, *Section 301 Tariffs: Thousands of Exclusion Requests from US Firms*, credited to Joe Brunk, Christine McDaniel, and Danielle Parks. The compilation draws on request and decision records from the Office of the U.S. Trade Representative (USTR). [QuantGov Section 301 data download](https://www.quantgov.org/tariffs) · [Mercatus codebook](https://quantgov-documentation.s3.amazonaws.com/Section-301-Tariffs-Codebook.pdf) · [USTR tariff actions and exclusion process](https://www.ustr.gov/issue-areas/enforcement/section-301-investigations/tariff-actions)

Applicant lobbying indicators come from LobbyView filings linked to the Section 301 applicant names. [LobbyView data downloads](https://www.lobbyview.org/data-download/datasets/) · [Kim (2018), *LobbyView: Firm-level Lobbying & Congressional Bills Database*](https://web.mit.edu/insong/www/pdf/lobbyview.pdf)

## Run locally

Use Stata 17 or newer from this folder. Install the three add-ons once.

```stata
ssc install ftools
ssc install reghdfe
ssc install estout
do exclusions.do
```

In batch mode, use `stata-se -b do exclusions.do` after installing the add-ons. `make_synthetic_inputs.do` creates the four list workbooks, the exact-match and seven-sheet review workbooks, and the filing dataset in `outputs/inputs/`. The example begins with recorded match decisions.

## From requests to approval models

1. Append the exact matches and the fuzzy pairs whose recorded `Handcheck` equals `o`. Collapse multiple filings to one lobbying indicator per name and quarter. Combine aliases for the same applicant, then merge the indicators onto the request lists.
2. Harmonize the four list layouts, preserve ten-character HTS codes with leading zeros, and construct HS2, HS4, and HS6 identifiers. Collapse quarter indicators to annual indicators. `lobby_first_2018` means the applicant lobbied in 2018 and had zero lobbying in 2017.
3. Compare approval models with HS2, HS4, and HS6 fixed effects and standard errors clustered by applicant and HS6 product. The approval specifications exclude List 4A. The intermediate-only 2018 specifications also restrict the sample to applicants with zero lobbying in 2017, as in the research code. The separate R-squared tables compare firm, HS6, and combined fixed effects and include List 4A.

`exclusions.do` retains the original sheet names, matching steps, regression specifications, and LaTeX table labels. It uses local paths, pads numeric HTS codes before the append, assigns zero to years without filing rows, and keeps the request lists as the merge population. It retains the table-producing specifications from the research script.

## Review the outputs

[Example approval models](example_approval_models.csv) contains the 12 specifications, their sample sizes, coefficients, standard errors, and R-squared values. The all-goods models use 1,728 requests. The intermediate-only models use 1,296 requests for 2017 lobbying and 840 for the restricted 2018 comparison. These results describe the fictional sample.

- `outputs/exclusion_requests.dta` contains the assembled request-level data, including List 4A.
- `outputs/lobby_approval.tex` and `outputs/lobby_approval_int.tex` contain the two approval tables.
- `outputs/fe_r2_comparison.tex` and `outputs/fe_r2_comparison_int.tex` contain the fixed-effects comparisons.
- `outputs/approval_models.csv` is the regenerated version of the example CSV.
