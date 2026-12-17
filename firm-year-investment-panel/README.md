# Firm-Year Investment Panel

This Stata example builds the annual firm panel for *Firm Lobbying and Investment Under Trade Policy Uncertainty*. It combines quarterly financial records, matched lobbying issue rows, and annual employment. All inputs are fictional. The lobbying rows start with firm identifiers already assigned by the linkage workflow.

## Data sources

The research panel draws its lobbying indicators from LobbyView filings linked to firms through the LobbyView–Compustat crosswalk. [LobbyView data downloads](https://www.lobbyview.org/data-download/datasets/) · [Kim (2018), *LobbyView: Firm-level Lobbying & Congressional Bills Database*](https://web.mit.edu/insong/www/pdf/lobbyview.pdf)

The quarterly financial records and annual employment records come from S&P Global Market Intelligence’s Compustat North America, accessed through Wharton Research Data Services (WRDS). [S&P Global Market Intelligence data on WRDS](https://wrds-www.wharton.upenn.edu/pages/about/data-vendors/sp-global-market-intelligence/)

## Run locally

Open Stata 17 or newer in this directory. Install `winsor2` once, then run the build.

```stata
ssc install winsor2
do build_panel.do
```

In batch mode, run `stata-se -b do build_panel.do` from this directory after installing `winsor2`. `make_synthetic_inputs.do` creates the three input datasets under `outputs/inputs/` each time the build runs. The build also writes the three annual panels and `investment_thresholds.csv` under `outputs/`.

## Panel construction

1. Recover quarterly capital expenditure and operating cash flow from fiscal-year cumulative values, then aggregate to the calendar year. The panel includes quarterly coverage counts. If an annual total has no contributing quarters, it stays missing.
2. Divide annual capital expenditure by lagged assets. Winsorize the rate at the 1st and 99th percentiles, then calculate each firm’s median of positive winsorized rates over 2000–2015. Compare the original annual rate with 3×, 2×, and 1.5× that historical median, using a strict greater-than rule.
3. Aggregate lobbying and trade lobbying to the firm-year. Issue codes `TRD` and `TAR` count as trade lobbying. Merge the latest industrial-format employment report in each calendar year and check that the panel has one row per firm-year.

The synthetic data include a June fiscal year-end, a missing quarter, a duplicate financial record with missing values, a firm with no pre-2016 history, and an employment report whose latest value is missing.

## Review the output

[Example threshold comparison](example_investment_thresholds.csv) counts the spikes under each definition from 2016 through 2019. In 2017, five of the seven firm-years have both an investment rate and a historical median. One crosses 3×, two cross 2×, and three cross 1.5×. The panel’s indicator is initialized to zero, so the summary gives the number of eligible firm-years separately.

`build_panel.do` retains the October 19 annual block’s variable names, comments, and calculations. It uses relative paths for synthetic inputs and adds the threshold comparison. The local filename for the 1.5× panel is `merged_annual_1.5x.dta`.
