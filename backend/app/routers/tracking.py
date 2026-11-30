"""Cycle and daily log endpoints (data logging module, Figure 3.3)."""
from datetime import date, timedelta

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from .. import services
from ..database import get_db
from ..models import CycleLog, DailyLog, Symptom, User
from ..schemas import SYMPTOMS, CycleIn, CycleOut, CycleUpdate, DailyLogIn, DailyLogOut
from ..security import get_current_user

router = APIRouter(tags=["tracking"])


# ------------------------------------------------------------------ cycles
@router.get("/cycles", response_model=list[CycleOut])
def list_cycles(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return services.user_cycles(db, user)


def _upsert_cycle(db: Session, user: User, body: CycleIn) -> CycleLog:
    cycles = services.user_cycles(db, user)
    same = next((c for c in cycles if c.start_date == body.start_date), None)
    if same is None:
        for c in cycles:
            end = c.end_date or (c.start_date + timedelta(days=user.avg_period_length - 1))
            if c.start_date < body.start_date <= end:
                raise HTTPException(
                    422,
                    f"{body.start_date} falls inside the period that started {c.start_date}",
                )
        # Starting a new cycle closes an open previous period if it was left open.
        prev = [c for c in cycles if c.start_date < body.start_date]
        if prev and prev[-1].end_date is None:
            prev[-1].end_date = min(
                body.start_date - timedelta(days=1), prev[-1].start_date + timedelta(days=user.avg_period_length - 1)
            )
        same = CycleLog(user_id=user.user_id, start_date=body.start_date)
        db.add(same)
    if body.end_date is not None:
        same.end_date = body.end_date
    if body.flow_intensity is not None:
        same.flow_intensity = body.flow_intensity
    db.flush()
    return same


@router.post("/cycles", response_model=CycleOut, status_code=201)
def create_cycle(body: CycleIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    """Log a period start (and optionally its end). Idempotent on start_date so offline retries are safe."""
    cycle = _upsert_cycle(db, user, body)
    services.recompute_cycles(db, user)
    db.commit()
    services.run_forecast(db, user)
    return cycle


@router.patch("/cycles/{cycle_id}", response_model=CycleOut)
def update_cycle(cycle_id: int, body: CycleUpdate, user: User = Depends(get_current_user),
                 db: Session = Depends(get_db)):
    cycle = db.get(CycleLog, cycle_id)
    if not cycle or cycle.user_id != user.user_id:
        raise HTTPException(404, "Cycle not found")
    if body.end_date is not None:
        if body.end_date < cycle.start_date or (body.end_date - cycle.start_date).days > 15:
            raise HTTPException(422, "end_date must be 0-15 days after the start date")
        if body.end_date > date.today():
            raise HTTPException(422, "end_date cannot be in the future")
        cycle.end_date = body.end_date
    if body.flow_intensity is not None:
        cycle.flow_intensity = body.flow_intensity
    services.recompute_cycles(db, user)
    db.commit()
    services.run_forecast(db, user)
    return cycle


@router.delete("/cycles/{cycle_id}", status_code=204)
def delete_cycle(cycle_id: int, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    cycle = db.get(CycleLog, cycle_id)
    if not cycle or cycle.user_id != user.user_id:
        raise HTTPException(404, "Cycle not found")
    db.delete(cycle)
    db.flush()
    services.recompute_cycles(db, user)
    db.commit()
    services.run_forecast(db, user)


# ------------------------------------------------------------------ daily logs
@router.get("/symptoms", response_model=list[str])
def symptom_catalogue():
    return SYMPTOMS


@router.get("/logs", response_model=list[DailyLogOut])
def list_logs(
    start: date | None = Query(None),
    end: date | None = Query(None),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    q = select(DailyLog).options(selectinload(DailyLog.symptoms)).where(DailyLog.user_id == user.user_id)
    if start:
        q = q.where(DailyLog.log_date >= start)
    if end:
        q = q.where(DailyLog.log_date <= end)
    return list(db.scalars(q.order_by(DailyLog.log_date)))


def _upsert_log(db: Session, user: User, log_date: date, body: DailyLogIn) -> DailyLog:
    if log_date > date.today():
        raise HTTPException(422, "You can't log a day in the future")
    if all(v in (None, "", []) for v in (body.flow_intensity, body.pain_intensity, body.mood, body.notes, body.symptoms)):
        raise HTTPException(422, "Please fill in at least one field before saving")
    log = db.scalar(select(DailyLog).where(DailyLog.user_id == user.user_id, DailyLog.log_date == log_date))
    if log is None:
        log = DailyLog(user_id=user.user_id, log_date=log_date)
        db.add(log)
    log.flow_intensity = body.flow_intensity
    log.pain_intensity = body.pain_intensity
    log.mood = body.mood
    log.notes = body.notes
    log.symptoms.clear()
    seen = set()
    for s in body.symptoms:
        if s.name not in seen:
            seen.add(s.name)
            log.symptoms.append(Symptom(user_id=user.user_id, symptom_name=s.name, severity=s.severity))
    log.cycle_id = services.cycle_for_date(services.user_cycles(db, user), log_date)
    db.flush()
    return log


@router.put("/logs/{log_date}", response_model=DailyLogOut)
def save_log(log_date: date, body: DailyLogIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    """Create or replace the log for a day (idempotent — safe to replay from the offline queue)."""
    log = _upsert_log(db, user, log_date, body)
    services.recompute_cycles(db, user)
    db.commit()
    db.refresh(log)
    return log


@router.delete("/logs/{log_date}", status_code=204)
def delete_log(log_date: date, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    log = db.scalar(select(DailyLog).where(DailyLog.user_id == user.user_id, DailyLog.log_date == log_date))
    if log:
        db.delete(log)
        db.commit()


# ------------------------------------------------------------------ offline sync
class SyncLog(DailyLogIn):
    log_date: date


class SyncIn(BaseModel):
    cycles: list[CycleIn] = []
    logs: list[SyncLog] = []


@router.post("/sync")
def sync(body: SyncIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    """Apply a batch of changes queued while the device was offline. Each item is reported separately."""
    results = {"cycles": [], "logs": []}
    for c in sorted(body.cycles, key=lambda c: c.start_date):
        try:
            with db.begin_nested():
                _upsert_cycle(db, user, c)
            results["cycles"].append({"start_date": c.start_date, "ok": True})
        except HTTPException as e:
            results["cycles"].append({"start_date": c.start_date, "ok": False, "error": e.detail})
    for l in body.logs:
        try:
            with db.begin_nested():
                _upsert_log(db, user, l.log_date, l)
            results["logs"].append({"log_date": l.log_date, "ok": True})
        except HTTPException as e:
            results["logs"].append({"log_date": l.log_date, "ok": False, "error": e.detail})
    services.recompute_cycles(db, user)
    db.commit()
    services.run_forecast(db, user)
    return results
