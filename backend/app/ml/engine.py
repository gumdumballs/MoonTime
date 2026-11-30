"""MoonTime Smart Predictions Engine.

Implements the engine described in section 3.4 of the report: instead of fixed calendar math it
"calculates moving averages, tracks standard deviations of cycle lengths and applies regression
lines across the user's history". When a trained model is available (see `train.py`) its estimate
is blended with the statistical one.

Pure functions only — no database access — so the same logic can be unit-tested and mirrored in
the mobile app's offline fallback.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field
from datetime import date, timedelta
from functools import lru_cache
from pathlib import Path

import numpy as np

LUTEAL_PHASE_DAYS = 14          # ovulation ~14 days before next period
FERTILE_BEFORE_OVULATION = 5
FERTILE_AFTER_OVULATION = 1
TYPICAL_MIN, TYPICAL_MAX = 21, 35  # adult reference range for cycle length
IRREGULAR_SD_DAYS = 7.0           # cycle-to-cycle variation above this is flagged
EWMA_ALPHA = 0.35


@dataclass
class CycleForecast:
    start: date
    end: date
    ovulation_start: date
    ovulation_end: date
    cycle_length: float
    uncertainty_days: int
    confidence: float
    method: str


@dataclass
class CycleStats:
    n_cycles: int
    lengths: list[int]
    mean: float | None
    sd: float | None
    ewma: float | None
    slope: float | None
    shortest: int | None
    longest: int | None
    irregular: bool
    reasons: list[str] = field(default_factory=list)


# ----------------------------------------------------------------------------- helpers
def cycle_lengths(starts: list[date]) -> list[int]:
    """Days between consecutive period start dates (only completed cycles)."""
    s = sorted(set(starts))
    return [(b - a).days for a, b in zip(s, s[1:])]


def ewma(values: list[float], alpha: float = EWMA_ALPHA) -> float:
    m = float(values[0])
    for v in values[1:]:
        m = alpha * v + (1 - alpha) * m
    return m


def trend_slope(values: list[float], window: int = 6) -> float:
    """Least-squares slope (days per cycle) over the most recent `window` cycles."""
    v = values[-window:]
    if len(v) < 3:
        return 0.0
    x = np.arange(len(v), dtype=float)
    slope, _ = np.polyfit(x, np.asarray(v, dtype=float), 1)
    return float(slope)


def robust_weights(lengths: list[int]) -> list[float]:
    """Down-weight likely missed logs (a cycle ~2x the median is often two cycles logged as one)."""
    if len(lengths) < 3:
        return [1.0] * len(lengths)
    med = float(np.median(lengths))
    return [0.25 if (l > 45 and abs(l - 2 * med) <= 7) else 1.0 for l in lengths]


def feature_vector(lengths: list[int]) -> list[float]:
    """Features used by the ML model. Must match train.py."""
    last = lengths[-3:]
    while len(last) < 3:
        last.insert(0, last[0])
    arr = np.asarray(lengths, dtype=float)
    return [
        float(last[-1]), float(last[-2]), float(last[-3]),
        float(arr.mean()), float(arr.std(ddof=1)) if len(arr) > 1 else 0.0,
        ewma(list(arr)), trend_slope(list(arr)), float(min(len(arr), 12)),
    ]


@lru_cache(maxsize=1)
def _load_model(path: str):
    p = Path(path)
    if not p.exists():
        return None
    try:
        import joblib

        return joblib.load(p)
    except Exception:  # corrupted / incompatible model file -> statistical only
        return None


# ----------------------------------------------------------------------------- statistics
def compute_stats(starts: list[date]) -> CycleStats:
    lengths = [l for l in cycle_lengths(starts) if 10 <= l <= 120]
    if not lengths:
        return CycleStats(0, [], None, None, None, None, None, None, False)
    arr = np.asarray(lengths, dtype=float)
    sd = float(arr.std(ddof=1)) if len(arr) > 1 else None
    reasons: list[str] = []
    recent = lengths[-6:]
    if sd is not None and len(lengths) >= 3 and sd > IRREGULAR_SD_DAYS:
        reasons.append(f"cycle length varies by about ±{sd:.0f} days")
    if len(recent) >= 2 and max(recent) - min(recent) > 9 and not reasons:
        reasons.append(f"recent cycles ranged from {min(recent)} to {max(recent)} days")
    out = [l for l in recent if l < TYPICAL_MIN or l > TYPICAL_MAX]
    if len(out) >= 2:
        reasons.append(f"{len(out)} of the last {len(recent)} cycles were outside {TYPICAL_MIN}-{TYPICAL_MAX} days")
    return CycleStats(
        n_cycles=len(lengths),
        lengths=lengths,
        mean=float(arr.mean()),
        sd=sd,
        ewma=ewma(lengths),
        slope=trend_slope(lengths),
        shortest=int(arr.min()),
        longest=int(arr.max()),
        irregular=bool(reasons),
        reasons=reasons,
    )


# ----------------------------------------------------------------------------- prediction
def predict_cycle_length(
    starts: list[date], baseline_length: int = 28, model_path: str | None = None
) -> tuple[float, float, float, str]:
    """Return (predicted_length, sd_estimate, confidence 0-1, method)."""
    lengths = [l for l in cycle_lengths(starts) if 10 <= l <= 120]
    n = len(lengths)
    if n == 0:
        return float(baseline_length), 4.0, 0.35, "baseline"

    w = robust_weights(lengths)
    weighted = [l for l, wt in zip(lengths, w) if wt == 1.0] or lengths
    smooth = ewma(weighted)
    slope = max(-1.0, min(1.0, trend_slope(weighted))) if n >= 4 else 0.0
    stat_pred = smooth + 0.5 * slope

    # Blend with the user's self-reported baseline while history is short.
    blend = n / (n + 2)
    stat_pred = blend * stat_pred + (1 - blend) * baseline_length

    sd = float(np.std(weighted, ddof=1)) if len(weighted) > 1 else 3.0
    sd = max(sd, 1.0)
    method = "adaptive-statistical"
    pred = stat_pred

    model = _load_model(model_path) if model_path else None
    if model is not None and n >= 3:
        try:
            ml_pred = float(model.predict([feature_vector(weighted)])[0])
            if 10 <= ml_pred <= 120:
                pred = 0.5 * stat_pred + 0.5 * ml_pred
                method = "hybrid-ml"
        except Exception:
            pass

    cv = sd / max(pred, 1.0)
    data_factor = min(1.0, 0.45 + n / 12)
    confidence = max(0.2, min(0.95, (1 - 2.5 * cv) * data_factor))
    return float(pred), sd, round(confidence, 2), method


def forecast(
    starts: list[date],
    period_durations: list[int] | None = None,
    baseline_length: int = 28,
    baseline_period: int = 5,
    horizon: int = 3,
    today: date | None = None,
    model_path: str | None = None,
) -> list[CycleForecast]:
    """Forecast the next `horizon` periods with ovulation/fertile windows."""
    if not starts:
        return []
    today = today or date.today()
    last_start = max(starts)
    length, sd, conf, method = predict_cycle_length(starts, baseline_length, model_path)
    durations = [d for d in (period_durations or []) if 1 <= d <= 15]
    period_len = round(float(np.mean(durations[-6:]))) if durations else baseline_period

    results: list[CycleForecast] = []
    anchor = last_start
    for k in range(1, horizon + 1):
        nxt = anchor + timedelta(days=round(length))
        # If the predicted day has already passed with no period logged, the period is late:
        # roll the first forecast forward to today rather than showing a date in the past.
        if k == 1 and nxt < today:
            nxt = today
        ovulation = nxt - timedelta(days=LUTEAL_PHASE_DAYS)
        results.append(
            CycleForecast(
                start=nxt,
                end=nxt + timedelta(days=period_len - 1),
                ovulation_start=ovulation - timedelta(days=FERTILE_BEFORE_OVULATION),
                ovulation_end=ovulation + timedelta(days=FERTILE_AFTER_OVULATION),
                cycle_length=round(length, 1),
                uncertainty_days=int(min(10, max(1, round(sd * math.sqrt(k))))),
                confidence=round(max(0.15, conf * (0.9 ** (k - 1))), 2),
                method=method,
            )
        )
        anchor = nxt
    return results


def phase_for_day(cycle_day: int, period_len: int, cycle_len: float) -> str:
    """Cycle phase for a 1-based cycle day."""
    ovulation_day = round(cycle_len) - LUTEAL_PHASE_DAYS
    if cycle_day <= period_len:
        return "menstrual"
    if ovulation_day - FERTILE_BEFORE_OVULATION <= cycle_day <= ovulation_day + FERTILE_AFTER_OVULATION:
        return "ovulation"
    if cycle_day < ovulation_day:
        return "follicular"
    return "luteal"
