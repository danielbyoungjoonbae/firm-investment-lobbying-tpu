# LobbyView–Compustat Firm-Name Linkage

A reproducible demo of the firm-name linkage workflow for *Firm Lobbying and Investment Under Trade Policy Uncertainty*. It starts with separate LobbyView-style client, filing, and issue tables and ends with a firm crosswalk to Compustat-style identifiers. The example uses fictional names, records, identifiers, and review decisions.

## Data sources

The research linkage uses LobbyView’s Client Level Data, Lobbying Report Level Data, and Per-Issue Text Data. LobbyView compiles U.S. federal lobbying disclosures filed under the Lobbying Disclosure Act. [LobbyView data downloads](https://www.lobbyview.org/data-download/datasets/) · [Kim (2018), *LobbyView: Firm-level Lobbying & Congressional Bills Database*](https://web.mit.edu/insong/www/pdf/lobbyview.pdf)

The firm names and GVKEYs come from S&P Global Market Intelligence’s Compustat North America annual fundamentals, accessed through Wharton Research Data Services (WRDS). [S&P Global Market Intelligence data on WRDS](https://wrds-www.wharton.upenn.edu/pages/about/data-vendors/sp-global-market-intelligence/)

## Workflow

```mermaid
flowchart LR
    I["Issue text"] --> C["Clean multiline records"]
    C --> M["Join reports to clients and issues"]
    L["Clients + reports"] --> M
    M --> G["Check existing GVKEYs"]
    F["Compustat-style names"] --> G
    G --> E["Match normalized names"]
    E --> W["Rank fuzzy candidates"]
    H["Recorded handcheck decisions"] --> A["Apply firm concordance"]
    W --> A
    E --> A
    G --> A
    A --> X["Firm crosswalk + linked lobbying records"]
```

1. **Construct the lobbying master.** `clean_issue_text.py` retains the original UUID-based reconstruction of multiline issue text. `combine.do` joins clients to reports on `lob_id` and reports to issue rows on `report_uuid`, retaining matched rows at each stage.
2. **Match identifiers and exact names.** `prepare_names.do` checks existing GVKEYs, creates temporary IDs for unmatched names with missing GVKEYs, and standardizes case, punctuation, spacing, and common corporate suffixes. `exact_matching.py` joins on the standardized name.
3. **Rank fuzzy candidates.** `matching.py` retains the original token index and inverse-document-frequency-weighted Jaccard score. It considers companies sharing at least one token and keeps up to five candidates per unmatched name at a score of 50 or higher, on a 0–100 scale.
4. **Apply the concordance.** `concordance.do` checks that the recorded review pairs are among the computed candidates, keeps approved fuzzy pairs, and appends exact pairs. It applies the links to the lobbying master and checks the resulting GVKEY against the Compustat-style reference set.

## Run locally

Use Python 3.10+ and Stata in batch mode on macOS or Linux. From the `lobbyview-compustat-linkage-demo` directory, run:

```sh
python3 -m pip install -r requirements.txt
STATA_BIN=stata-se bash run_demo.sh
```

Set `STATA_BIN` to the full path of your Stata executable if needed. Set `PYTHON_BIN` to your environment's Python executable if it differs from `python3`. The script writes intermediates, Stata logs, and the final datasets to `outputs/`.

## Inspect the examples

- [Ranked candidates](example_fuzzy_candidates.csv) shows the tied operating-company and holding-company candidates for Fern Mesa.
- [Review decisions](handcheck_synthetic.csv) records which fictional entity to link and which case remains unresolved.
- [Final crosswalk](example_crosswalk.csv) shows five linked clients and two unresolved clients, including identifier, exact-name, and reviewed-fuzzy links. The crosswalk keeps unresolved clients visible. The filtered Stata dataset contains linked issue rows.

## How the research workflow used review

For the research run, two agents independently assessed fuzzy candidates, and the Stata concordance consumed the recorded handcheck decisions. The input contained 1,726 fuzzy candidate pairs, of which 460 had recorded handcheck approvals before the final joins and duplicate resolution. Those counts describe candidate pairs.

The demo uses CSV exports and a fixed synthetic review file to make the review step reproducible. The original research pipeline uses Excel workbooks for that handoff.
