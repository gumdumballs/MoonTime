from datetime import date, timedelta

from app.ml import engine


def starts_from(lengths, first=date(2026, 1, 1)):
    s = [first]
    for l in lengths:
        s.append(s[-1] + timedelta(days=l))
    return s


def test_no_history_uses_baseline():
    length, sd, conf, method = engine.predict_cycle_length([date(2026, 1, 1)], baseline_length=31)
    assert length == 31 and method == "baseline" and conf < 0.5


def test_regular_cycles_high_confidence():
    s = starts_from([28, 28, 29, 28, 28, 27])
    length, sd, conf, _ = engine.predict_cycle_length(s, 28)
    assert abs(length - 28) < 1
    assert conf > 0.7
    assert not engine.compute_stats(s).irregular


def test_irregular_cycles_flagged_and_less_confident():
    s = starts_from([25, 41, 30, 47, 28, 39])
    _, sd, conf, _ = engine.predict_cycle_length(s, 28)
    stats = engine.compute_stats(s)
    assert stats.irregular and stats.reasons
    assert sd > 7 and conf < 0.6


def test_trend_is_followed():
    s = starts_from([26, 27, 28, 29, 30, 31])
    length, *_ = engine.predict_cycle_length(s, 28)
    assert length > 29.0  # adapts beyond a plain average (28.5)


def test_missed_log_downweighted():
    s = starts_from([28, 29, 57, 28, 28])  # 57 = a forgotten period
    length, *_ = engine.predict_cycle_length(s, 28)
    assert length < 31


def test_forecast_windows():
    s = starts_from([28, 28, 28])
    fc = engine.forecast(s, [5, 5], today=s[-1] + timedelta(days=3))
    assert len(fc) == 3
    f = fc[0]
    assert (f.start - s[-1]).days == 28
    assert (f.end - f.start).days == 4
    assert f.ovulation_start < f.ovulation_end < f.start
    assert fc[1].uncertainty_days >= fc[0].uncertainty_days


def test_late_period_rolls_forward():
    s = starts_from([28, 28])
    today = s[-1] + timedelta(days=35)
    fc = engine.forecast(s, today=today)
    assert fc[0].start == today


def test_phases():
    assert engine.phase_for_day(2, 5, 28) == "menstrual"
    assert engine.phase_for_day(8, 5, 28) == "follicular"
    assert engine.phase_for_day(14, 5, 28) == "ovulation"
    assert engine.phase_for_day(22, 5, 28) == "luteal"
