from datetime import date

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import services
from ..database import get_db
from ..models import CycleLog, User
from ..schemas import LoginIn, ProfileIn, RegisterIn, TokenOut, UserOut
from ..security import create_access_token, get_current_user, hash_password, verify_password

router = APIRouter(tags=["auth & profile"])


@router.post("/auth/register", response_model=TokenOut, status_code=201)
def register(body: RegisterIn, db: Session = Depends(get_db)):
    if db.scalar(select(User).where(User.email == body.email.lower())):
        raise HTTPException(status.HTTP_409_CONFLICT, "An account with this email already exists")
    user = User(email=body.email.lower(), password_hash=hash_password(body.password), name=body.name.strip())
    db.add(user)
    db.commit()
    return TokenOut(access_token=create_access_token(user.user_id))


@router.post("/auth/login", response_model=TokenOut)
def login(body: LoginIn, db: Session = Depends(get_db)):
    user = db.scalar(select(User).where(User.email == body.email.lower()))
    if not user or not verify_password(body.password, user.password_hash):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Incorrect email or password")
    return TokenOut(access_token=create_access_token(user.user_id))


@router.get("/me", response_model=UserOut)
def me(user: User = Depends(get_current_user)):
    return user


@router.put("/me/profile", response_model=UserOut)
def update_profile(body: ProfileIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    for field in ("name", "age", "avg_cycle_length", "avg_period_length"):
        val = getattr(body, field)
        if val is not None:
            setattr(user, field, val)
    if body.last_period_start:
        exists = db.scalar(
            select(CycleLog).where(CycleLog.user_id == user.user_id, CycleLog.start_date == body.last_period_start)
        )
        if not exists:
            cycle = CycleLog(user_id=user.user_id, start_date=body.last_period_start)
            # If the period should already be over, close it using the stated average duration.
            from datetime import timedelta

            est_end = body.last_period_start + timedelta(days=user.avg_period_length - 1)
            if est_end < date.today():
                cycle.end_date = est_end
            db.add(cycle)
            db.flush()
    user.profile_completed = True
    services.recompute_cycles(db, user)
    db.commit()
    return user


@router.delete("/me", status_code=204)
def delete_account(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    """Right to erasure: removes the account and all health data."""
    db.delete(user)
    db.commit()
