# Joint Investment and Lobbying Model

This Python example fits the joint model of a firm’s investment spike and trade lobbying decision for *Firm Lobbying and Investment Under Trade Policy Uncertainty*. The four outcomes are neither, lobbying only, an investment spike only, and both.

## Data sources

The research model’s prepared firm inputs use the annual panel for financial and employment measures, lobbying history, and trade lobbying in 2017. The underlying lobbying records are from LobbyView. [LobbyView data downloads](https://www.lobbyview.org/data-download/datasets/) · [Kim (2018), *LobbyView: Firm-level Lobbying & Congressional Bills Database*](https://web.mit.edu/insong/www/pdf/lobbyview.pdf)

The underlying financial and employment records are from S&P Global Market Intelligence’s Compustat North America, accessed through Wharton Research Data Services (WRDS). This Python example starts with a synthetic version of the prepared firm inputs. [S&P Global Market Intelligence data on WRDS](https://wrds-www.wharton.upenn.edu/pages/about/data-vendors/sp-global-market-intelligence/)

## Run locally

Use Python 3.10 or newer. The example output was generated with Python 3.13.5, NumPy 2.5.5, pandas 3.1.2, and SciPy 1.18.1. From this folder, run these commands in a Python environment with the required packages.

```sh
python3 -m pip install -r requirements.txt
python3 run_demo.py
```

The included `synthetic_firms.csv` contains one row per fictional firm. To recreate it with the fixed seed, run `python3 make_synthetic_data.py`.

## From firm inputs to a joint fit

1. **Prepare the firm sample.** The synthetic data enter where Block 1 of `model_5_2.ipynb` hands off `firm_df` to Block 2. The generator simulates profits, assets, employment, lobbying history, sectors, historical median investment rates, and tariff exposure. It retains Block 1’s 10% and 20% average profit-loss calibration targets for mild and severe tariffs. It draws the two observed indicators jointly from the model at a specified synthetic parameter vector.
2. **Compute the four probabilities.** `CoverageLikelihood` evaluates gains from different levels of exemption coverage, including the zero-coverage option. It uses twice the firm’s historical median investment rate as the spike cutoff and integrates over lobbying productivity using 32 Gauss–Legendre nodes. The support screen keeps a common estimation sample across the gamma grid.
3. **Fit and compare.** `run_bfgs` retains the notebook’s bounded L-BFGS-B fit at each fixed gamma. It compares the supported fits by their unpenalized log likelihood. The returned grid results report the optimizer status and the number of unsupported outcomes for each gamma.

The likelihood, support screen, optimizer, variable names, and comments in `joint_model.py` come from Block 2. The local runner replaces the notebook cell that calls the model. Lobbying history groups follow the notebook’s coding for the most recent pre-2017 general lobbying year: 2016 (0), 2013–15 (1), and earlier or no recorded lobbying (2). The 2017 decision is **trade** lobbying.

## Review the results

[Example outcome shares](example_outcome_shares.csv) summarizes the bundled 180-firm run. All five grid points reported convergence and supported all observed outcomes. The highest likelihood was at gamma = 0.3 for data simulated at gamma = 0.5. The best fit put the exemption probability and fixed cost at or near their respective optimizer bounds, so this run illustrates the fit workflow and its diagnostics.

- `outputs/gamma_grid_fits.csv` reports the fitted parameters, log likelihoods, and optimizer diagnostics for the full grid.
- `outputs/observed_and_fitted_shares.csv` compares the four outcome shares at the best supported fit.
- `outputs/firm_probabilities.csv` reports all four probabilities and the observed-outcome log-likelihood contribution for each included firm.
- `outputs/support_exclusions.csv` records any firms excluded by the common support check.

The estimates and outcome shares are for the simulated sample. The example demonstrates the estimation workflow, including its numerical support and convergence diagnostics.
