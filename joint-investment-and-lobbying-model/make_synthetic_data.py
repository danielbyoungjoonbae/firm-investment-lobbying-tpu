from pathlib import Path

import numpy as np
import pandas as pd
from scipy.optimize import brentq
from scipy.special import logit

from joint_model import CoverageLikelihood, prepare_coverage_data

SEED = 340
N_FIRMS = 180
SIMULATION_GAMMA = 0.5


def make_synthetic_firms():
    """Generate the firm-level inputs that Block 1 prepares for Block 2."""
    rng = np.random.default_rng(SEED)
    gvkey = [f"SYN{index:04d}" for index in range(1, N_FIRMS + 1)]
    sector = rng.choice(["31", "33", "42"], size=N_FIRMS, p=[0.50, 0.30, 0.20])
    lobby_group = rng.integers(0, 3, size=N_FIRMS)
    employment = np.exp(rng.normal(-0.1, 0.65, size=N_FIRMS))
    assets = 450 * employment ** 0.6 * rng.uniform(0.75, 1.35, size=N_FIRMS)
    profit = assets * rng.uniform(0.16, 0.36, size=N_FIRMS)
    median_inv_rate = rng.uniform(0.015, 0.045, size=N_FIRMS)

    # Use simulated exposure in place of the observed pre-period risk inputs.
    exposure = rng.uniform(0.10, 1.0, size=N_FIRMS)
    exposure[:8] = 0
    n_eligible_inputs = np.ceil(6 * exposure).astype(int)

    # Target average profit declines, as in Block 1.
    target_decline_1 = 0.10  # Mild tariffs: 10%
    target_decline_2 = 0.20  # Severe tariffs: 20%

    def average_profit_decline(lam):
        return np.mean(1 - np.exp(-lam * exposure))

    def calibrate_lambda(target):
        lower = 0.0
        upper = 1.0
        while average_profit_decline(upper) < target:
            upper *= 2
        return brentq(lambda lam: average_profit_decline(lam) - target, lower, upper)

    lambda_1 = calibrate_lambda(target_decline_1)
    lambda_2 = calibrate_lambda(target_decline_2)
    firm_df = pd.DataFrame({
        "gvkey": gvkey,
        "gross_profit": profit,
        "assets_2016q4": assets,
        "employment_2016": employment,
        "median_inv_rate": median_inv_rate,
        "M_tau1": np.exp(-lambda_1 * exposure),
        "M_tau2": np.exp(-lambda_2 * exposure),
        "n_eligible_inputs": n_eligible_inputs,
        "sector_naics2_2016": sector,
        "lobby_group": lobby_group,
        "prod_inv": 0,
        "lobby_2017": 0,
    })

    # Draw the observed indicators from the four joint choice probabilities.
    est = prepare_coverage_data(firm_df)
    model = CoverageLikelihood(est, beta=0.90, a_sigma=1.06)
    params = np.array([
        logit(0.65), logit(0.45), np.log(0.012), np.log(1.3), np.log(0.85),
        *np.log(model.cost_scale * np.array([0.034, 0.058, 0.095])[model.groups]),
        0.50,
        *[{"31": 0.0, "33": 0.12, "42": -0.15}[value] for value in model.sectors],
    ])
    joint_p = np.exp(model.joint_log_probabilities(params, SIMULATION_GAMMA)).reshape(-1, 4)
    np.testing.assert_allclose(joint_p.sum(axis=1), 1.0, atol=1e-10, rtol=0)
    outcomes = [rng.choice(4, p=probabilities) for probabilities in joint_p]
    firm_df["prod_inv"], firm_df["lobby_2017"] = np.unravel_index(outcomes, (2, 2))
    return firm_df


if __name__ == "__main__":
    output = Path(__file__).with_name("synthetic_firms.csv")
    make_synthetic_firms().to_csv(output, index=False, lineterminator="\n")
