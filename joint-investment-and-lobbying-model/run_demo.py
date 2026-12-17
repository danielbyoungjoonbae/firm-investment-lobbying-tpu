from pathlib import Path

import pandas as pd

from joint_model import run_bfgs


def main():
    project_dir = Path(__file__).resolve().parent
    firm_df = pd.read_csv(
        project_dir / "synthetic_firms.csv",
        dtype={"gvkey": "string", "sector_naics2_2016": "string"},
    )
    bfgs_results = run_bfgs(firm_df)

    output_dir = project_dir / "outputs"
    output_dir.mkdir(exist_ok=True)
    bfgs_results["fits"].drop(columns="params").to_csv(
        output_dir / "gamma_grid_fits.csv", index=False, float_format="%.8g",
    )
    bfgs_results["fit_summary"].to_csv(
        output_dir / "observed_and_fitted_shares.csv", index_label="outcome", float_format="%.8g",
    )
    bfgs_results["firm_results"].to_csv(
        output_dir / "firm_probabilities.csv", index=False, float_format="%.8g",
    )
    bfgs_results["support_exclusions"].to_csv(
        output_dir / "support_exclusions.csv", index=False,
    )


if __name__ == "__main__":
    main()
