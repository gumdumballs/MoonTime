"""Create a demo account with ~8 months of realistic data for presentations.

    python -m scripts.seed_demo
Login: demo@moontime.app / moontime123
"""
import random
from datetime import date, timedelta

from sqlalchemy import select

from app import services
from app.database import Base, SessionLocal, engine
from app.models import CommunityPost, CycleLog, DailyLog, Symptom, User
from app.security import hash_password

EMAIL, PASSWORD = "demo@moontime.app", "moontime123"


def main(seed: int = 3):
    rng = random.Random(seed)
    Base.metadata.create_all(bind=engine)
    db = SessionLocal()
    old = db.scalar(select(User).where(User.email == EMAIL))
    if old:
        db.delete(old)
        db.commit()

    user = User(email=EMAIL, password_hash=hash_password(PASSWORD), name="Mawar", age=23,
                avg_cycle_length=30, avg_period_length=5, profile_completed=True)
    db.add(user)
    db.flush()

    lengths = [29, 33, 27, 38, 31, 26, 35, 30]  # mildly irregular user
    start = date.today() - timedelta(days=sum(lengths) + 6)
    starts = [start]
    for l in lengths:
        starts.append(starts[-1] + timedelta(days=l))
    for s in starts:
        if s > date.today():
            break
        dur = rng.choice([4, 5, 5, 6])
        end = s + timedelta(days=dur - 1)
        db.add(CycleLog(user_id=user.user_id, start_date=s, end_date=end if end < date.today() else None))
    db.flush()

    flows = ["heavy", "heavy", "medium", "light", "spotting", "spotting"]
    for ci, s in enumerate(starts):
        nxt = starts[ci + 1] if ci + 1 < len(starts) else date.today() + timedelta(days=1)
        d = s
        while d < nxt and d <= date.today():
            day = (d - s).days + 1
            days_to_next = (nxt - d).days
            if day <= 5 or days_to_next <= 4 or rng.random() < 0.25:
                log = DailyLog(user_id=user.user_id, log_date=d)
                syms = []
                if day <= 5:
                    log.flow_intensity = flows[min(day - 1, 5)]
                    log.pain_intensity = max(1, min(10, round(rng.gauss(7 - day, 1.2))))
                    syms += rng.sample(["cramps", "backaches", "fatigue", "bloating", "headache"], k=rng.randint(1, 3))
                    log.mood = rng.choice(["irritated", "sad", "neutral", "calm"])
                elif days_to_next <= 4:
                    syms += rng.sample(["bloating", "cravings", "acne", "breast_tenderness", "mood_swings", "insomnia"],
                                       k=rng.randint(1, 3))
                    log.mood = rng.choice(["irritated", "anxious", "sad", "neutral"])
                    log.pain_intensity = rng.choice([None, 2, 3])
                else:
                    log.mood = rng.choice(["happy", "calm", "energetic", "neutral"])
                for name in syms:
                    log.symptoms.append(Symptom(user_id=user.user_id, symptom_name=name, severity=rng.randint(1, 3)))
                db.add(log)
            d += timedelta(days=1)
    db.flush()
    services.recompute_cycles(db, user)
    db.commit()

    for title, body, anon in [
        ("Period came 5 days late?", "Has anyone else had a late period during exam week? Stress is real.", False),
        ("Cramp remedies", "Heat pad + light stretching works best for me. What helps you?", True),
        ("Tracking for my doctor visit", "Exported my last 6 cycles as PDF, my doctor found it really helpful!", False),
    ]:
        db.add(CommunityPost(user_id=user.user_id, title=title, body=body, anonymous=anon, likes=rng.randint(0, 20)))
    db.commit()
    services.run_forecast(db, user)
    print(f"Seeded demo user {EMAIL} / {PASSWORD}")


if __name__ == "__main__":
    main()
