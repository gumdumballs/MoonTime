"""Train and evaluate the MoonTime cycle-length model.

    python -m app.ml.train                      # synthetic data (for development)
    python -m app.ml.train --csv cycles.csv     # real data: columns user_id,start_date

The synthetic generator simulates regular users and irregular (PCOS-like) users with drift and
noise so the pipeline can be developed before real data is collected. Replace it with a real
dataset (e.g. an anonymised export from MoonTime users, or a public dataset such as FedCycleData)
before reporting accuracy figures in the final report.

Evaluation compares three predictors on held-out users using MAE (days):
  * calendar  – mean of previous cycles (what most apps do)
  * statistical – MoonTime adaptive statistical engine
  * hybrid    – statistical + gradient boosting model
"""
from __future__ import annotations

import argparse
import csv
from collections import defaultdict
from datetime import date, timedelta
from pathlib import Path

import numpy as np
from sklearn.ensemble import GradientBoostingRegressor

from . import engine

ROOT = Path(__file__).resolve().parent
DEFAULT_OUT = ROOT / "artifacts" / "cycle_model.joblib"


def synthetic_users(n_users: int = 600, seed: int = 7) -> list[list[int]]:
    rng = np.random.default_rng(seed)
    users = []
    for _ in range(n_users):
        irregular = rng.random() < 0.3
        n = int(rng.integers(8, 25))
        if irregular:
            base, noise, drift = rng.normal(36, 5), rng.uniform(5, 11), rng.normal(0, 0.4)
        else:
            base, noise, drift = rng.normal(28.5, 2.2), rng.uniform(0.8, 3), rng.normal(0, 0.12)
        lengths, ar = [], 0.0
        for i in range(n):
            ar = 0.4 * ar + rng.normal(0, noise)  # autocorrelated variation
            l = base + drift * i + ar
            if irregular and rng.random() < 0.08:
                l += rng.uniform(15, 40)  # occasional long anovulatory cycle
            lengths.append(int(np.clip(round(l), 18, 90)))
        users.append(lengths)
    return users


def users_from_csv(path: str) -> list[list[int]]:
    starts: dict[str, list[date]] = defaultdict(list)
    with open(path, newline="") as f:
        for row in csv.DictReader(f):
            starts[row["user_id"]].append(date.fromisoformat(row["start_date"]))
    return [ls for s in starts.values() if len(ls := engine.cycle_lengths(s)) >= 4]


def build_xy(users: list[list[int]]):
    X, y = [], []
    for lengths in users:
        for t in range(3, len(lengths)):
            X.append(engine.feature_vector(lengths[:t]))
            y.append(lengths[t])
    return np.asarray(X), np.asarray(y, dtype=float)


def evaluate(users: list[list[int]], model) -> dict[str, float]:
    errs = defaultdict(list)
    for lengths in users:
        for t in range(3, len(lengths)):
            hist, actual = lengths[:t], lengths[t]
            starts = [date(2020, 1, 1)]
            for l in hist:
                starts.append(starts[-1] + timedelta(days=l))
            errs["calendar"].append(abs(np.mean(hist) - actual))
            stat, *_ = engine.predict_cycle_length(starts, 28, None)
            errs["statistical"].append(abs(stat - actual))
            ml = float(model.predict([engine.feature_vector(hist)])[0])
            errs["hybrid"].append(abs(0.5 * stat + 0.5 * ml - actual))
    return {k: float(np.mean(v)) for k, v in errs.items()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--csv", help="CSV with columns user_id,start_date")
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    args = ap.parse_args()

    users = users_from_csv(args.csv) if args.csv else synthetic_users()
    rng = np.random.default_rng(0)
    idx = rng.permutation(len(users))
    cut = int(0.8 * len(users))
    train = [users[i] for i in idx[:cut]]
    test = [users[i] for i in idx[cut:]]

    X, y = build_xy(train)
    model = GradientBoostingRegressor(n_estimators=250, max_depth=3, learning_rate=0.05, subsample=0.8, random_state=0)
    model.fit(X, y)

    metrics = evaluate(test, model)
    print(f"users: train={len(train)} test={len(test)}  samples={len(y)}")
    for k, v in metrics.items():
        print(f"  MAE {k:<12} {v:5.2f} days")

    import joblib

    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    joblib.dump(model, args.out)
    print(f"saved model -> {args.out}")


if __name__ == "__main__":
    main()
