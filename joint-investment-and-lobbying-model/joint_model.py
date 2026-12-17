import numpy as np
import pandas as pd
from numpy.polynomial.legendre import leggauss
from scipy.optimize import minimize
from scipy.special import expit, log_ndtr, logsumexp, ndtri_exp


def standardize_gvkey(values):
    return (values.astype("string").str.strip()
            .str.replace(r"\.0$", "", regex=True).str.zfill(6))


COVERAGE_DELTA = 0.87
COVERAGE_QUADRATURE_NODES = 32
COVERAGE_STARTS = 1
COVERAGE_GAMMAS = [0.1, 0.3, 0.5, 0.7, 0.9]
PROBABILITY_LOGIT_LIMIT = 9.0

# Result columns are indexed by [investment spike, trade lobbying].
OUTCOME_NAMES = (
    "p_neither", "p_lobby_only", "p_invest_only", "p_both",
)


def prepare_coverage_data(firms, coverage=None):
    """Prepare a firm-level sample using the two indicators from Block 1."""
    est = firms.copy().reset_index(drop=True)
    if est.empty:
        raise ValueError("Empty estimation sample")
    if est.gvkey.isna().any() or est.gvkey.duplicated().any():
        raise ValueError("Estimation data require one nonmissing gvkey per row")

    if coverage is not None:
        if coverage.gvkey.isna().any():
            raise ValueError("Missing gvkey in coverage_df")
        inputs = ["gvkey", "mild_input_multipliers"]
        if "severe_multiplier" in coverage:
            inputs.append("severe_multiplier")
        details = coverage[inputs].copy()
        est["gvkey"] = standardize_gvkey(est["gvkey"])
        details["gvkey"] = standardize_gvkey(details["gvkey"])
        est = est.merge(details, on="gvkey", how="left", validate="one_to_one")
        if "severe_multiplier" in est:
            est["M_tau2"] = est.severe_multiplier

    numeric = [
        "gross_profit", "assets_2016q4", "employment_2016", "median_inv_rate", "M_tau1", "M_tau2",
        "lobby_group", "prod_inv", "lobby_2017",
    ]
    if not np.isfinite(est[numeric].to_numpy(float)).all():
        raise ValueError("Missing or nonfinite firm inputs")
    if (est[["gross_profit", "assets_2016q4", "employment_2016", "median_inv_rate"]] <= 0).any().any():
        raise ValueError("Profits, assets, employment and historical median rates must be positive")
    if not est.M_tau1.between(0, 1, inclusive="right").all():
        raise ValueError("M_tau1 must be in (0, 1]")
    for name in ("prod_inv", "lobby_2017"):
        if not est[name].isin([0, 1]).all():
            raise ValueError(f"{name} must be binary")
    if not est.lobby_group.isin([0, 1, 2]).all():
        raise ValueError("lobby_group must be 0, 1, or 2")

    multipliers = []
    if coverage is None:
        counts = est.n_eligible_inputs.to_numpy(float)
        if not np.isfinite(counts).all() or (counts < 0).any() or (counts != np.floor(counts)).any():
            raise ValueError("Eligible input counts must be nonnegative integers")
        for firm, mild, count in zip(est.gvkey, est.M_tau1, counts.astype(int), strict=True):
            if mild < 1 and count == 0:
                raise ValueError(f"{firm}: positive mild tariff loss with no eligible inputs")
            multipliers.append(np.full(count, np.exp(np.log(mild) / count)) if count else np.array([]))
    else:
        for firm, values in zip(est.gvkey, est.mild_input_multipliers, strict=True):
            values = np.asarray(values, dtype=float)
            if values.ndim != 1 or not np.isfinite(values).all() or ((values <= 0) | (values > 1)).any():
                raise ValueError(f"{firm}: expected a vector of mild input multipliers in (0, 1]")
            multipliers.append(values)
        est["M_tau1"] = [np.prod(values) for values in multipliers]

    # Smaller multipliers yield greater gains from exemptions. A multiplier
    # of one gives no exemption benefit and is never targeted.
    est["coverage_inputs"] = [np.sort(values[values < 1]) for values in multipliers]
    if ((est.M_tau2 <= 0) | (est.M_tau2 > est.M_tau1 + 1e-12) | (est.M_tau1 <= 0)).any():
        raise ValueError("Require 0 < M_tau2 <= M_tau1; supply severe_multiplier if needed")
    return est


def screen_coverage_support(est, beta, a_sigma, gammas):
    """Keep one sample whose observed outcomes have support across the gamma grid."""
    max_probability = expit(PROBABILITY_LOGIT_LIMIT)
    lobby = est.lobby_2017.eq(1).to_numpy()
    no_eligible_inputs = est.coverage_inputs.map(len).eq(0).to_numpy()
    spike_threshold = 2 * est.median_inv_rate.to_numpy(float)
    mild = est.M_tau1.to_numpy(float).copy()
    # An investment spike with no lobbying uses n=0. With lobbying, the
    # largest investment benefit is bounded by covering all eligible inputs
    # at the maximum h'. Waiting could always choose that same coverage.
    for row in np.flatnonzero(lobby & est.prod_inv.eq(1).to_numpy()):
        mild[row] = np.prod(max_probability + (1 - max_probability) * est.coverage_inputs.iloc[row])

    gammas = np.asarray(gammas, dtype=float)
    denom = 1 - beta * (1 - gammas)
    discount = beta * gammas / (1 - beta)
    best_multiplier = max_probability * mild + (1 - max_probability) * est.M_tau2.to_numpy(float)
    profit_per_asset = (est.gross_profit / est.assets_2016q4).to_numpy(float)
    rate_ceiling = (a_sigma - 1) * profit_per_asset[:, None] * (
        (1 + best_multiplier[:, None] * discount) / denom
    )
    common_ceiling = rate_ceiling.min(axis=1)
    unsupported_spike = est.prod_inv.eq(1).to_numpy() & (spike_threshold >= common_ceiling)
    unsupported = (lobby & no_eligible_inputs) | unsupported_spike
    exclusions = est.loc[unsupported, ["gvkey", "prod_inv", "lobby_2017"]].assign(
        reason=np.where(
            (lobby & no_eligible_inputs)[unsupported],
            "Lobbying has no eligible input with an exemption benefit",
            "Observed spike exceeds attainable investment rate on the gamma grid",
        ),
        spike_threshold=spike_threshold[unsupported],
        lowest_gamma_specific_rate_ceiling=common_ceiling[unsupported],
    )
    if unsupported.all():
        raise ValueError("No firms have supported outcomes across the gamma grid")
    return est.loc[~unsupported].reset_index(drop=True), exclusions


class CoverageLikelihood:
    def __init__(self, est, beta, a_sigma, nodes=32):
        if not (0 < beta < 1 and a_sigma > 1):
            raise ValueError("Require 0 < beta < 1 and a_sigma > 1")
        self.est = est
        self.beta = beta
        self.a_sigma = a_sigma
        self.groups = np.sort(est.lobby_group.unique())
        self.group = np.searchsorted(self.groups, est.lobby_group.to_numpy())
        self.profit = est.gross_profit.to_numpy(float)
        self.assets = est.assets_2016q4.to_numpy(float)
        log_employment = np.log(est.employment_2016.to_numpy(float))
        self.log_employment_center = float(np.median(log_employment))
        self.log_employment_centered = log_employment - self.log_employment_center

        sector = est["sector_naics2_2016"].astype("string").str.strip()
        sector = sector.replace("", pd.NA).fillna("Unknown")
        sector_counts = sector.value_counts().sort_index()
        self.reference_sector = sector_counts.idxmax()
        self.sectors = sector_counts.index.drop(self.reference_sector).tolist()
        self.sector_indicators = (
            sector.to_numpy(dtype=str)[:, None] == np.asarray(self.sectors, dtype=str)
        ).astype(float)

        self.threshold = 2 * est.median_inv_rate.to_numpy(float)
        self.mild = est.M_tau1.to_numpy(float)
        self.severe = est.M_tau2.to_numpy(float)
        self.lobby = est.lobby_2017.to_numpy(int)
        self.invest = est.prod_inv.to_numpy(int)
        self.cost_scale = float(np.median(self.profit))
        self.rate_scale = float(np.median(self.threshold))
        self.rows = np.arange(len(est))
        self.batches = []
        inputs = est.coverage_inputs.to_list()
        counts = np.array([len(values) for values in inputs])
        for count in np.unique(counts):
            rows = np.flatnonzero(counts == count)
            log_units = np.log(np.arange(1, count + 1, dtype=float)) / COVERAGE_DELTA
            for start in range(0, len(rows), 128):
                block = rows[start:start + 128]
                log_inputs = np.log(np.stack([inputs[row] for row in block]))
                self.batches.append((block, log_inputs, log_units))

        nodes, weights = leggauss(nodes)
        self.log_nodes = np.log((nodes + 1) / 2)
        self.log_weights = np.log(weights / 2)
        self._payoff_key = None
        self._payoffs = []

    def unpack(self, params):
        q, h_prime = expit(params[:2])
        fixed_cost = self.cost_scale * np.exp(params[2])
        mean_k = self.rate_scale * np.exp(params[3])
        sigma_phi = np.exp(params[4])
        group_end = 5 + len(self.groups)
        log_phi_means = params[5:group_end] - np.log(self.cost_scale)
        log_employment_coef = params[group_end]
        sector_coefs = params[group_end + 1:]
        return q, h_prime, fixed_cost, mean_k, sigma_phi, log_phi_means, log_employment_coef, sector_coefs

    @staticmethod
    def _best_gains(log_phi, net_wait, net_invest, log_units):
        """Maximize over n>0 and the n=0 option with zero incremental gain."""
        if not len(log_units):
            zero = np.zeros_like(log_phi)
            return zero, zero
        with np.errstate(over="ignore", under="ignore"):
            variable_cost = np.exp(log_units - log_phi[:, :, None])
        wait = np.maximum(0, (net_wait[:, None, :] - variable_cost).max(axis=2))
        invest = np.maximum(0, (net_invest[:, None, :] - variable_cost).max(axis=2))
        return wait, invest

    def _prepare_payoffs(self, gamma, q, h_prime, fixed_cost):
        key = (gamma, q, h_prime, fixed_cost)
        if key == self._payoff_key:
            return self._payoffs

        denom = 1 - self.beta * (1 - gamma)
        discount = self.beta * gamma / (1 - self.beta)
        psi_zero = q * self.mild + (1 - q) * self.severe
        base_invest = (self.a_sigma - 1) * self.profit / denom * (1 + discount * psi_zero)
        scale = self.profit * discount * q / denom
        payoffs = []
        for rows, log_inputs, log_units in self.batches:
            log_gain_terms = np.log(h_prime) + np.log(-np.expm1(log_inputs)) - log_inputs
            log_gains = np.logaddexp(0.0, log_gain_terms)
            cumulative_gain = np.cumsum(log_gains, axis=1)
            # Compute the gain with expm1 for small differences and keep
            # both exponential arguments bounded for severe input losses.
            mild_with_exemptions = np.exp(np.log(self.mild[rows, None]) + cumulative_gain)
            bw = scale[rows, None] * mild_with_exemptions * -np.expm1(-cumulative_gain)
            net_wait = bw - fixed_cost
            net_invest = self.a_sigma * bw - fixed_cost
            entry = []
            for net_gain in (net_wait, net_invest):
                with np.errstate(divide="ignore"):
                    limits = log_units - np.log(np.maximum(net_gain, 0.0))
                entry.append(limits.min(axis=1, initial=np.inf))
            wait_entry, invest_entry = entry
            assets = self.assets[rows]
            threshold = self.threshold[rows]
            base_gap = base_invest[rows] - assets * threshold
            spike_entry = self._spike_entry(
                base_gap, invest_entry, net_wait, net_invest, log_units,
            )
            payoffs.append((
                rows, net_wait, net_invest, log_units, wait_entry, invest_entry,
                spike_entry, base_invest[rows], base_gap,
            ))
        self._payoff_key = key
        self._payoffs = payoffs
        return payoffs

    def _spike_entry(self, base_gap, invest_entry, net_wait, net_invest, log_units):
        """Find where the upper investment-rate cutoff exceeds the spike threshold."""
        entry = np.where(base_gap > 0, -np.inf, np.inf)
        entry[base_gap == 0] = invest_entry[base_gap == 0]
        if not len(log_units):
            return entry

        max_increment = (
            net_invest.max(axis=1, initial=0.0) - net_wait.max(axis=1, initial=0.0)
        )
        reachable = (base_gap < 0) & (max_increment + base_gap > 0)
        gap = base_gap[reachable]
        if not len(gap):
            return entry
        lo = invest_entry[reachable]
        # The investment envelope can fall by at most max(n**(1/delta)) / phi
        # from its limit at infinite phi. This brackets a positive spike gap.
        hi = np.log(2) + log_units[-1] - np.log(max_increment[reachable] + gap)
        wait_net, invest_net = net_wait[reachable], net_invest[reachable]
        # The invest branch always picks at least as much coverage as the
        # wait branch, so its incremental advantage is increasing in phi.
        for _ in range(32):
            mid = (lo + hi) / 2
            wait, invest = self._best_gains(mid[:, None], wait_net, invest_net, log_units)
            above = (invest[:, 0] - wait[:, 0] + gap) > 0
            lo = np.where(above, lo, mid)
            hi = np.where(above, mid, hi)
        entry[reachable] = (lo + hi) / 2
        return entry

    def _normal_interval(self, lo, hi, draw_rows):
        """Return the log mass and conditional quantile nodes for normal intervals."""
        # Use the smaller tail for intervals entirely above the mean.
        right_tail = lo >= 0
        log_upper = log_ndtr(np.where(right_tail, -lo, hi))
        log_lower = log_ndtr(np.where(right_tail, -hi, lo))
        with np.errstate(divide="ignore"):
            log_mass = log_upper + np.log(-np.expm1(log_lower - log_upper))
        log_quantiles = np.logaddexp(
            log_lower[draw_rows, None], log_mass[draw_rows, None] + self.log_nodes,
        )
        draws = ndtri_exp(log_quantiles)
        return log_mass, np.where(right_tail[draw_rows, None], -draws, draws)

    def joint_log_probabilities(self, params, gamma, observed_only=False):
        """Return log P(spike, lobbying | firm inputs, gamma)."""
        q, h_prime, fixed_cost, mean_k, sigma, means, log_employment_coef, sector_coefs = self.unpack(params)
        mu = means[self.group] + log_employment_coef * self.log_employment_centered
        mu += self.sector_indicators @ sector_coefs
        result = np.full((len(self.est), 2, 2), -np.inf)

        for payoff in self._prepare_payoffs(gamma, q, h_prime, fixed_cost):
            rows, net_wait, net_invest, log_units, wait_entry, invest_entry, spike_entry, base, gap = payoff
            lo_limit = np.full(len(rows), -np.inf)
            hi_limit = np.full(len(rows), np.inf)
            cuts = np.sort(np.column_stack((lo_limit, invest_entry, wait_entry, spike_entry, hi_limit)), axis=1)
            for lo, hi in zip(cuts.T[:-1], cuts.T[1:], strict=True):
                lobby_wait = lo >= wait_entry
                lobby_invest = lo >= invest_entry
                spike_possible = lo >= spike_entry
                active = lo < hi
                if observed_only:
                    observed_lobby, observed_spike = self.lobby[rows], self.invest[rows]
                    matches_wait = (observed_spike == 0) & (observed_lobby == lobby_wait)
                    matches_invest = (observed_lobby == lobby_invest) & ((observed_spike == 0) | spike_possible)
                    active &= matches_wait | matches_invest
                if not active.any():
                    continue

                firm = rows[active]
                lobby_wait = lobby_wait[active]
                lobby_invest = lobby_invest[active]
                spike_possible = spike_possible[active]
                left = (lo[active] - mu[firm]) / sigma
                right = (hi[active] - mu[firm]) / sigma
                log_mass, quantiles = self._normal_interval(left, right, lobby_invest)
                if lobby_invest.any():
                    evaluate = active & (lo >= invest_entry)
                    log_phi = mu[rows[evaluate], None] + sigma * quantiles
                    wait, invest = self._best_gains(
                        log_phi, net_wait[evaluate], net_invest[evaluate], log_units,
                    )
                    increase = np.zeros((len(firm), len(self.log_nodes)))
                    increase[lobby_invest] = np.maximum(0.0, invest - wait)
                else:
                    increase = np.zeros((len(firm), 1))

                assets = self.assets[firm, None]
                threshold = self.threshold[firm, None]
                cutoff = (base[active, None] + increase) / assets
                spike_width = np.maximum(0.0, (gap[active, None] + increase) / assets)
                with np.errstate(divide="ignore"):
                    log_wait = -cutoff / mean_k
                    log_invest_low = np.log(-np.expm1(-np.minimum(threshold, cutoff) / mean_k))
                    log_spike = -threshold / mean_k + np.log(-np.expm1(-spike_width / mean_k))
                log_spike = np.where(spike_possible[:, None], log_spike, -np.inf)

                labels = ((0, lobby_wait), (0, lobby_invest), (1, lobby_invest))
                for conditional, (spike, lobby) in zip((log_wait, log_invest_low, log_spike), labels, strict=True):
                    integrated = log_mass + logsumexp(conditional + self.log_weights, axis=1)
                    index = (firm, spike, lobby.astype(int))
                    result[index] = np.logaddexp(result[index], integrated)
        return result

    def log_likelihood(self, params, gamma):
        """One contribution per firm from its observed investment/lobbying pair."""
        joint = self.joint_log_probabilities(params, gamma, observed_only=True)
        return joint[self.rows, self.invest, self.lobby]

    def fit(self, gammas, starts=COVERAGE_STARTS):
        """Optimize the joint likelihood at each fixed gamma."""
        gammas = np.asarray(gammas, dtype=float)
        if gammas.ndim != 1 or not len(gammas) or not np.all((0 < gammas) & (gammas < 1)):
            raise ValueError("gamma grid must be a nonempty vector in (0, 1)")
        if starts < 1:
            raise ValueError("Use at least one optimizer start")

        bounds = np.array([
            (-PROBABILITY_LOGIT_LIMIT, PROBABILITY_LOGIT_LIMIT),
            (-PROBABILITY_LOGIT_LIMIT, PROBABILITY_LOGIT_LIMIT),
            (-24., 8.), (-12., 8.), (-4., 3.),
            *[(-24., 24.) for _ in self.groups],
            (-18., 18.),
            *[(-18., 18.) for _ in self.sectors],
        ])
        base = np.zeros(len(bounds))
        # Start with a fixed cost equal to 0.01% of median baseline profit.
        base[2] = np.log(0.0001)
        rng = np.random.default_rng(340)
        results = []
        print(f"Estimation sample: {len(self.est):,} firms", flush=True)
        print(f"Reference NAICS2 sector: {self.reference_sector}; "
              f"employment reference (thousands): {np.exp(self.log_employment_center):.6g}", flush=True)

        for gamma in gammas:
            print(f"Fitting binary decisions with L-BFGS-B at gamma={gamma:.3f}", flush=True)
            gamma_bounds = bounds.copy()
            spike_only = (self.invest == 1) & (self.lobby == 0) & (self.mild > self.severe)
            if spike_only.any():
                denom = 1 - self.beta * (1 - gamma)
                discount = self.beta * gamma / (1 - self.beta)
                rate_scale = (self.a_sigma - 1) * self.profit[spike_only] / self.assets[spike_only] / denom
                required_q = (
                    (self.threshold[spike_only] / rate_scale - 1) / discount
                    - self.severe[spike_only]
                ) / (self.mild[spike_only] - self.severe[spike_only])
                min_q = required_q.max()
                if min_q >= expit(gamma_bounds[0, 1]):
                    raise ValueError("An investment spike without lobbying has zero support")
                if min_q > expit(gamma_bounds[0, 0]):
                    gamma_bounds[0, 0] = np.log(min_q) - np.log1p(-min_q)
            base = np.clip(base, gamma_bounds[:, 0], gamma_bounds[:, 1])
            if base[0] == gamma_bounds[0, 0]:
                base[0] = gamma_bounds[0].mean()

            def objective(params):
                ll = self.log_likelihood(params, gamma)
                # Keep the original estimation penalty for trial points.
                # Final grid comparisons use the unpenalized log likelihood.
                return -np.sum(np.where(np.isfinite(ll), ll, -1e4))

            candidates = []
            for start in range(starts):
                initial = base if start == 0 else np.clip(
                    base + rng.normal(0, 1.2, len(base)), gamma_bounds[:, 0], gamma_bounds[:, 1],
                )
                print(f"  Running start {start + 1}/{starts}...", flush=True)
                # SciPy estimates the gradient with bounded finite differences
                # in the transformed parameter coordinates.
                result = minimize(
                    objective, initial, method="L-BFGS-B", bounds=gamma_bounds,
                    options={"maxiter": 300, "gtol": 1e-4, "ftol": 1e-9,
                             "eps": 1e-5, "maxls": 40},
                )
                ll = self.log_likelihood(result.x, gamma)
                candidates.append((result, ll))
                print(
                    f"  Start {start + 1}/{starts} | log likelihood {ll.sum():.3f} | "
                    f"{result.nfev:,} evaluations | {result.message}",
                    flush=True,
                )

            result, ll = max(candidates, key=lambda pair: (np.isfinite(pair[1]).sum(), -pair[0].fun))
            supported = int(np.isfinite(ll).sum())
            q, h_prime, fixed_cost, mean_k, sigma, means, log_employment_coef, sector_coefs = self.unpack(result.x)
            results.append({
                "gamma": gamma, "q": q, "h_prime": h_prime,
                "fixed_cost": fixed_cost, "mean_k": mean_k, "sigma_log_phi": sigma,
                **{f"mean_log_phi_group_{g}": mean for g, mean in zip(self.groups, means)},
                "log_employment_coef": log_employment_coef,
                "reference_sector": self.reference_sector,
                "employment_reference": np.exp(self.log_employment_center),
                "log_likelihood": ll.sum(),
                "unsupported": len(ll) - supported,
                "optimizer_success": bool(result.success),
                "optimizer_message": str(result.message),
                "optimizer_iterations": int(result.nit),
                "optimizer_evaluations": int(result.nfev),
                "params": result.x,
                **{f"sector_coef_{sector}": coef for sector, coef in zip(self.sectors, sector_coefs)},
            })
            print(f"  Supported: {supported:,}/{len(ll):,}; log likelihood: {ll.sum():.3f}", flush=True)
            if supported == len(ll):
                base = result.x
            else:
                unsupported_firms = self.est.loc[~np.isfinite(ll), "gvkey"].astype(str)
                print(f"  First unsupported gvkeys: {', '.join(unsupported_firms.head(10))}", flush=True)
        return pd.DataFrame(results)


def run_bfgs(
    firm_df, *, beta=0.90, a_sigma=1.06, gammas=COVERAGE_GAMMAS,
    starts=COVERAGE_STARTS, nodes=COVERAGE_QUADRATURE_NODES, coverage_df=None,
):
    """Fit the supplied gamma grid using the notebook's prepared firm data."""
    coverage_est = prepare_coverage_data(firm_df, coverage_df)
    coverage_gammas = np.asarray(gammas, dtype=float)
    if (coverage_gammas.ndim != 1 or not coverage_gammas.size
            or not np.all((0 < coverage_gammas) & (coverage_gammas < 1))):
        raise ValueError("gamma grid must be a nonempty vector in (0, 1)")
    coverage_est, coverage_support_exclusions = screen_coverage_support(
        coverage_est, beta, a_sigma, coverage_gammas,
    )
    if not coverage_support_exclusions.empty:
        print("Firms excluded by the common support check:")
        print(coverage_support_exclusions.to_string(index=False))
    coverage_model = CoverageLikelihood(coverage_est, beta, a_sigma, nodes)
    coverage_results = coverage_model.fit(coverage_gammas, starts)
    print(coverage_results.drop(columns="params").to_string(index=False))
    supported_fits = coverage_results.loc[coverage_results.unsupported.eq(0)]
    if supported_fits.empty:
        raise RuntimeError("No fit supports every observed outcome. See the gvkeys above.")
    best_coverage_fit = supported_fits.loc[supported_fits.log_likelihood.idxmax()]
    if not best_coverage_fit.optimizer_success:
        print("The best supported fit did not report optimizer convergence.")

    joint_logp = coverage_model.joint_log_probabilities(
        best_coverage_fit.params, best_coverage_fit.gamma,
    )
    joint_p = np.exp(joint_logp).reshape(len(coverage_est), -1)
    coverage_firm_results = coverage_est[["gvkey", "lobby_2017", "prod_inv"]].assign(
        log_likelihood_contribution=joint_logp[
            coverage_model.rows, coverage_model.invest, coverage_model.lobby
        ],
        **dict(zip(OUTCOME_NAMES, joint_p.T, strict=True)),
    )
    coverage_fit_summary = pd.DataFrame({
        "observed": [
            ((coverage_model.invest == spike) & (coverage_model.lobby == lobby)).mean()
            for spike, lobby in np.ndindex(2, 2)
        ],
        "fitted": joint_p.mean(axis=0),
    }, index=OUTCOME_NAMES)
    print("\nObserved and fitted shares:")
    print(coverage_fit_summary.to_string())
    return {
        "fits": coverage_results,
        "best_fit": best_coverage_fit,
        "firm_results": coverage_firm_results,
        "fit_summary": coverage_fit_summary,
        "support_exclusions": coverage_support_exclusions,
    }
