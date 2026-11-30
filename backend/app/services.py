"""Business logic shared by the routers: cycle bookkeeping, predictions, insights."""
from __future__ import annotations

from collections import Counter, defaultdict
from datetime import date

from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from .config import get_settings
from .ml import engine
from .models import CycleLog, DailyLog, Prediction, User

settings = get_settings()
FLOW_ORDER = ["none", "spotting", "light", "medium", "heavy"]
POSITIVE_MOODS = {"happy", "calm", "energetic"}
NEGATIVE_MOODS = {"sad", "irritated", "anxious", "depressed", "confused"}


def user_cycles(db: Session, user: User) -> list[CycleLog]:
    return list(db.scalars(select(CycleLog).where(CycleLog.user_id == user.user_id).order_by(CycleLog.start_date)))


def recompute_cycles(db: Session, user: User) -> list[CycleLog]:
    """Refresh derived columns (cycle length, period duration, dominant flow) and re-link daily logs."""
    cycles = user_cycles(db, user)
    for i, c in enumerate(cycles):
        nxt = cycles[i + 1] if i + 1 < len(cycles) else None
        c.cycle_length_days = (nxt.start_date - c.start_date).days if nxt else None
        c.period_duration_days = (c.end_date - c.start_date).days + 1 if c.end_date else None
        c.cycle_phase = None if nxt else "current"
    logs = list(db.scalars(select(DailyLog).where(DailyLog.user_id == user.user_id).order_by(DailyLog.log_date)))
    for log in logs:
        log.cycle_id = cycle_for_date(cycles, log.log_date)
    # Dominant flow per cycle from daily logs, unless the user set it explicitly.
    by_cycle: dict[int, list[str]] = defaultdict(list)
    for log in logs:
        if log.cycle_id and log.flow_intensity and log.flow_intensity != "none":
            by_cycle[log.cycle_id].append(log.flow_intensity)
    for c in cycles:
        if by_cycle.get(c.cycle_id):
            c.flow_intensity = max(by_cycle[c.cycle_id], key=FLOW_ORDER.index)
    # Keep the user's average fields up to date for the profile screen and cold-start blending.
    lengths = [c.cycle_length_days for c in cycles if c.cycle_length_days and 10 <= c.cycle_length_days <= 120]
    if lengths:
        user.avg_cycle_length = round(sum(lengths[-6:]) / len(lengths[-6:]))
    durations = [c.period_duration_days for c in cycles if c.period_duration_days]
    if durations:
        user.avg_period_length = round(sum(durations[-6:]) / len(durations[-6:]))
    return cycles


def cycle_for_date(cycles: list[CycleLog], d: date) -> int | None:
    match = None
    for c in cycles:
        if c.start_date <= d:
            match = c.cycle_id
        else:
            break
    return match


def run_forecast(db: Session, user: User, persist: bool = True, today: date | None = None):
    cycles = user_cycles(db, user)
    starts = [c.start_date for c in cycles]
    durations = [c.period_duration_days for c in cycles if c.period_duration_days]
    fc = engine.forecast(
        starts,
        durations,
        baseline_length=user.avg_cycle_length,
        baseline_period=user.avg_period_length,
        today=today,
        model_path=settings.model_path,
    )
    if persist and fc:
        # Replace outstanding predictions; keep past ones for accuracy tracking.
        today_ = today or date.today()
        db.execute(
            delete(Prediction).where(Prediction.user_id == user.user_id, Prediction.prediction_start_date >= today_)
        )
        last_cycle = cycles[-1].cycle_id if cycles else None
        for f in fc:
            db.add(
                Prediction(
                    user_id=user.user_id,
                    cycle_id=last_cycle,
                    prediction_start_date=f.start,
                    prediction_end_date=f.end,
                    ovulation_window_start=f.ovulation_start,
                    ovulation_window_end=f.ovulation_end,
                    predicted_cycle_length=f.cycle_length,
                    uncertainty_days=f.uncertainty_days,
                    confidence_score=f.confidence,
                    method=f.method,
                )
            )
        db.commit()
    return fc


def forecast_to_dict(f: engine.CycleForecast) -> dict:
    return {
        "prediction_start_date": f.start,
        "prediction_end_date": f.end,
        "ovulation_window_start": f.ovulation_start,
        "ovulation_window_end": f.ovulation_end,
        "predicted_cycle_length": f.cycle_length,
        "uncertainty_days": f.uncertainty_days,
        "confidence_score": f.confidence,
        "method": f.method,
    }


def dashboard(db: Session, user: User, today: date | None = None) -> dict:
    today = today or date.today()
    cycles = user_cycles(db, user)
    fc = run_forecast(db, user, persist=True, today=today)
    stats = engine.compute_stats([c.start_date for c in cycles])
    current = cycles[-1] if cycles else None
    cycle_day = phase = days_until = None
    message = "Log your last period to start getting predictions."
    if current and current.start_date <= today:
        cycle_day = (today - current.start_date).days + 1
        cycle_len = fc[0].cycle_length if fc else user.avg_cycle_length
        period_len = current.period_duration_days or user.avg_period_length
        phase = engine.phase_for_day(cycle_day, period_len, cycle_len)
        if fc:
            days_until = (fc[0].start - today).days
            late = (today - current.start_date).days - round(fc[0].cycle_length)
            if late > 0:
                message = f"Your period is {late} day{'s' if late != 1 else ''} later than predicted."
            elif phase == "menstrual" and not current.end_date:
                message = f"Day {cycle_day} of your period. Tap 'Period ended' when it finishes."
            elif days_until == 0:
                message = "Your period may start today."
            else:
                message = f"Your period is likely to start around {fc[0].start.strftime('%B %d')}"
                if fc[0].uncertainty_days > 1:
                    message += f" (±{fc[0].uncertainty_days} days)"
                message += "."
    return {
        "name": user.name,
        "today": today,
        "cycle_day": cycle_day,
        "phase": phase,
        "days_until_next_period": days_until,
        "current_cycle": current,
        "prediction": forecast_to_dict(fc[0]) if fc else None,
        "upcoming": [forecast_to_dict(f) for f in fc],
        "message": message,
        "irregular": stats.irregular,
    }


def insights(db: Session, user: User, today: date | None = None) -> dict:
    """Personalised wellness insights from historical logs (objective 1 & significance 'Personalized Wellness Insights')."""
    cycles = user_cycles(db, user)
    stats = engine.compute_stats([c.start_date for c in cycles])
    logs = list(db.scalars(select(DailyLog).where(DailyLog.user_id == user.user_id).order_by(DailyLog.log_date)))
    cycle_by_id = {c.cycle_id: c for c in cycles}

    symptom_counts: Counter[str] = Counter()
    mood_counts: Counter[str] = Counter()
    phase_pain: dict[str, list[int]] = defaultdict(list)
    phase_mood: dict[str, Counter] = defaultdict(Counter)
    phase_symptoms: dict[str, Counter] = defaultdict(Counter)
    pain_series = []

    for log in logs:
        c = cycle_by_id.get(log.cycle_id) if log.cycle_id else None
        phase = None
        if c:
            day = (log.log_date - c.start_date).days + 1
            clen = c.cycle_length_days or user.avg_cycle_length
            plen = c.period_duration_days or user.avg_period_length
            phase = engine.phase_for_day(day, plen, clen)
        for s in log.symptoms:
            symptom_counts[s.symptom_name] += 1
            if phase:
                phase_symptoms[phase][s.symptom_name] += 1
        if log.mood:
            mood_counts[log.mood] += 1
            if phase:
                phase_mood[phase][log.mood] += 1
        if log.pain_intensity:
            pain_series.append({"date": log.log_date, "pain": log.pain_intensity})
            if phase:
                phase_pain[phase].append(log.pain_intensity)

    tips: list[str] = []
    if stats.irregular:
        tips.append(
            "Your cycles look irregular (" + "; ".join(stats.reasons) + "). Irregular cycles can have many causes, "
            "including stress, sleep and conditions such as PCOS. Consider exporting a report and discussing it "
            "with a doctor."
        )
    if phase_pain.get("menstrual"):
        avg = sum(phase_pain["menstrual"]) / len(phase_pain["menstrual"])
        if avg >= 7:
            tips.append(
                f"Your average period pain is {avg:.1f}/10. Severe period pain that disrupts daily life is worth "
                "raising with a healthcare professional."
            )
    for phase, counter in phase_symptoms.items():
        if counter:
            name, cnt = counter.most_common(1)[0]
            if cnt >= 3:
                tips.append(f"You often log {name.replace('_', ' ')} during your {phase} phase.")
    neg = sum(v for k, v in phase_mood.get("luteal", Counter()).items() if k in NEGATIVE_MOODS)
    tot = sum(phase_mood.get("luteal", Counter()).values())
    if tot >= 4 and neg / tot >= 0.5:
        tips.append("Low or irritable moods cluster in the days before your period — a common premenstrual pattern.")
    if not tips:
        tips.append("Keep logging daily — insights become more personal after two or three cycles.")

    return {
        "cycle_stats": {
            "cycles_tracked": stats.n_cycles,
            "average_length": round(stats.mean, 1) if stats.mean else None,
            "variation_sd": round(stats.sd, 1) if stats.sd else None,
            "shortest": stats.shortest,
            "longest": stats.longest,
            "trend_days_per_cycle": round(stats.slope, 2) if stats.slope is not None else None,
            "irregular": stats.irregular,
            "irregular_reasons": stats.reasons,
        },
        "cycle_history": [
            {"start_date": c.start_date, "length": c.cycle_length_days, "period_days": c.period_duration_days}
            for c in cycles
        ],
        "top_symptoms": [{"name": k, "count": v} for k, v in symptom_counts.most_common(8)],
        "mood_distribution": dict(mood_counts),
        "avg_pain_by_phase": {k: round(sum(v) / len(v), 1) for k, v in phase_pain.items()},
        "symptoms_by_phase": {k: dict(v.most_common(5)) for k, v in phase_symptoms.items()},
        "pain_series": pain_series[-90:],
        "tips": tips,
        "disclaimer": "MoonTime insights are informational and are not a medical diagnosis.",
    }
