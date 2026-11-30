"""Clinical-ready report generation (objective 3): CSV and PDF exports."""
from __future__ import annotations

import csv
import io
from collections import Counter
from datetime import date

import numpy as np
from sqlalchemy import select
from sqlalchemy.orm import Session

from .ml import engine
from .models import CycleLog, DailyLog, MedicalSummary, Prediction, Report, User
from .schemas import ReportIn


def _select_cycles(db: Session, user: User, req: ReportIn) -> tuple[list[CycleLog], date | None, date | None]:
    cycles = list(db.scalars(select(CycleLog).where(CycleLog.user_id == user.user_id).order_by(CycleLog.start_date)))
    start, end = req.date_range_start, req.date_range_end
    if req.last_n_cycles:
        cycles = cycles[-req.last_n_cycles:]
        start = cycles[0].start_date if cycles else None
        end = date.today()
    else:
        if start:
            cycles = [c for c in cycles if c.start_date >= start]
        if end:
            cycles = [c for c in cycles if c.start_date <= end]
    return cycles, start, end


def build_report(db: Session, user: User, req: ReportIn) -> tuple[Report, dict]:
    cycles, start, end = _select_cycles(db, user, req)
    q = select(DailyLog).where(DailyLog.user_id == user.user_id).order_by(DailyLog.log_date)
    if start:
        q = q.where(DailyLog.log_date >= start)
    if end:
        q = q.where(DailyLog.log_date <= end)
    logs = list(db.scalars(q))
    preds = []
    if req.include_predictions:
        preds = list(
            db.scalars(
                select(Prediction)
                .where(Prediction.user_id == user.user_id, Prediction.prediction_start_date >= date.today())
                .order_by(Prediction.prediction_start_date)
            )
        )

    all_starts = [c.start_date for c in db.scalars(select(CycleLog).where(CycleLog.user_id == user.user_id))]
    # Statistics over the selected (completed) cycles.
    lengths = [c.cycle_length_days for c in cycles if c.cycle_length_days]
    arr = np.asarray(lengths, dtype=float) if lengths else None
    durations = [c.period_duration_days for c in cycles if c.period_duration_days]
    pains = [l.pain_intensity for l in logs if l.pain_intensity]
    sym = Counter(s.symptom_name for l in logs for s in l.symptoms)
    irregular = engine.compute_stats(all_starts).irregular

    summary = {
        "cycles_included": len(cycles),
        "avg_cycle_length": round(float(arr.mean()), 1) if arr is not None else None,
        "cycle_length_sd": round(float(arr.std(ddof=1)), 1) if arr is not None and len(arr) > 1 else None,
        "shortest_cycle": int(arr.min()) if arr is not None else None,
        "longest_cycle": int(arr.max()) if arr is not None else None,
        "avg_period_duration": round(sum(durations) / len(durations), 1) if durations else None,
        "avg_pain": round(sum(pains) / len(pains), 1) if pains else None,
        "top_symptoms": ", ".join(f"{k.replace('_', ' ')} ({v})" for k, v in sym.most_common(5)) or None,
        "irregular": irregular,
    }

    report = Report(
        user_id=user.user_id,
        date_range_start=start,
        date_range_end=end,
        format=req.format,
        include_symptoms=req.include_symptoms,
        include_predictions=req.include_predictions,
    )
    report.summary = MedicalSummary(user_id=user.user_id, **summary)
    db.add(report)
    db.commit()
    db.refresh(report)
    return report, {"cycles": cycles, "logs": logs, "predictions": preds, "summary": summary}


def _cycle_number_and_day(cycles: list[CycleLog], d: date) -> tuple[int | None, int | None]:
    num = day = None
    for i, c in enumerate(cycles, 1):
        if c.start_date <= d:
            num, day = i, (d - c.start_date).days + 1
    return num, day


def to_csv(user: User, report: Report, data: dict) -> str:
    buf = io.StringIO()
    w = csv.writer(buf)
    s = data["summary"]
    w.writerow(["MoonTime Menstrual Health Report"])
    w.writerow(["Patient name", user.name])
    w.writerow(["Age", user.age or ""])
    w.writerow(["Period covered", report.date_range_start or "all", report.date_range_end or "today"])
    w.writerow(["Generated", report.generated_at.strftime("%Y-%m-%d %H:%M") if report.generated_at else ""])
    w.writerow([])
    w.writerow(["SUMMARY"])
    for k, v in s.items():
        w.writerow([k.replace("_", " ").capitalize(), "" if v is None else v])
    w.writerow([])
    w.writerow(["CYCLES"])
    w.writerow(["Cycle #", "Start date", "End date", "Cycle length (days)", "Period duration (days)", "Dominant flow"])
    for i, c in enumerate(data["cycles"], 1):
        w.writerow([i, c.start_date, c.end_date or "", c.cycle_length_days or "", c.period_duration_days or "",
                    c.flow_intensity or ""])
    w.writerow([])
    w.writerow(["DAILY LOGS"])
    header = ["Date", "Cycle #", "Cycle day", "Flow", "Pain (1-10)", "Mood"]
    if report.include_symptoms:
        header += ["Symptoms (severity 1-3)"]
    header += ["Notes"]
    w.writerow(header)
    for l in data["logs"]:
        num, day = _cycle_number_and_day(data["cycles"], l.log_date)
        row = [l.log_date, num or "", day or "", l.flow_intensity or "", l.pain_intensity or "", l.mood or ""]
        if report.include_symptoms:
            row.append("; ".join(f"{s.symptom_name.replace('_', ' ')} ({s.severity})" for s in l.symptoms))
        row.append(l.notes or "")
        w.writerow(row)
    if report.include_predictions and data["predictions"]:
        w.writerow([])
        w.writerow(["PREDICTIONS"])
        w.writerow(["Predicted start", "Predicted end", "Fertile window start", "Fertile window end",
                    "Uncertainty (± days)", "Confidence", "Method"])
        for p in data["predictions"]:
            w.writerow([p.prediction_start_date, p.prediction_end_date, p.ovulation_window_start,
                        p.ovulation_window_end, p.uncertainty_days, f"{p.confidence_score:.0%}", p.method])
    w.writerow([])
    w.writerow(["Self-reported data recorded in the MoonTime app. Not a diagnosis."])
    return buf.getvalue()


def to_pdf(user: User, report: Report, data: dict) -> bytes:
    from reportlab.lib import colors
    from reportlab.lib.pagesizes import A4
    from reportlab.lib.styles import getSampleStyleSheet
    from reportlab.lib.units import mm
    from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

    pink = colors.HexColor("#E0577F")
    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=A4, leftMargin=18 * mm, rightMargin=18 * mm, topMargin=16 * mm,
                            bottomMargin=16 * mm, title="MoonTime Health Report")
    st = getSampleStyleSheet()
    st["Title"].textColor = pink
    body = st["BodyText"]
    small = st["BodyText"].clone("small", fontSize=8, leading=10)

    def table(rows, widths=None):
        t = Table(rows, colWidths=widths, repeatRows=1)
        t.setStyle(TableStyle([
            ("BACKGROUND", (0, 0), (-1, 0), pink),
            ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
            ("FONTSIZE", (0, 0), (-1, -1), 8),
            ("GRID", (0, 0), (-1, -1), 0.25, colors.HexColor("#F3C3D1")),
            ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#FFF4F7")]),
            ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ]))
        return t

    s = data["summary"]
    els = [
        Paragraph("MoonTime Menstrual Health Report", st["Title"]),
        Paragraph(f"<b>Name:</b> {user.name} &nbsp;&nbsp; <b>Age:</b> {user.age or '-'} &nbsp;&nbsp; "
                  f"<b>Period covered:</b> {report.date_range_start or 'all records'} to "
                  f"{report.date_range_end or 'today'}", body),
        Spacer(1, 6),
        Paragraph("Summary", st["Heading2"]),
        table([["Measure", "Value"]] + [[k.replace("_", " ").capitalize(),
                                          ("Yes" if v is True else "No" if v is False else ("-" if v is None else str(v)))]
                                         for k, v in s.items()], [70 * mm, 100 * mm]),
        Spacer(1, 8),
        Paragraph("Cycles", st["Heading2"]),
        table([["#", "Start", "End", "Length", "Period days", "Flow"]] +
              [[i, str(c.start_date), str(c.end_date or "-"), c.cycle_length_days or "-",
                c.period_duration_days or "-", c.flow_intensity or "-"] for i, c in enumerate(data["cycles"], 1)]),
        Spacer(1, 8),
        Paragraph("Daily logs", st["Heading2"]),
    ]
    rows = [["Date", "Flow", "Pain", "Mood"] + (["Symptoms"] if report.include_symptoms else []) + ["Notes"]]
    for l in data["logs"]:
        r = [str(l.log_date), l.flow_intensity or "", l.pain_intensity or "", l.mood or ""]
        if report.include_symptoms:
            r.append(Paragraph(", ".join(s.symptom_name.replace("_", " ") for s in l.symptoms), small))
        r.append(Paragraph(l.notes or "", small))
        rows.append(r)
    els.append(table(rows))
    if report.include_predictions and data["predictions"]:
        els += [Spacer(1, 8), Paragraph("Predicted upcoming periods", st["Heading2"]),
                table([["Start", "End", "Fertile window", "± days", "Confidence"]] +
                      [[str(p.prediction_start_date), str(p.prediction_end_date),
                        f"{p.ovulation_window_start} – {p.ovulation_window_end}", p.uncertainty_days,
                        f"{p.confidence_score:.0%}"] for p in data["predictions"]])]
    els += [Spacer(1, 10), Paragraph("Self-reported data recorded in the MoonTime app. This report is not a diagnosis.",
                                     small)]
    doc.build(els)
    return buf.getvalue()
