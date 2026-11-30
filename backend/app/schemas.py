"""Request/response models with the validation rules from the System Workflow (Figure 3.3)."""
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator, model_validator

FlowLevel = Literal["none", "spotting", "light", "medium", "heavy"]
Mood = Literal["happy", "calm", "neutral", "sad", "irritated", "anxious", "depressed", "confused", "energetic"]

# Symptom list from the prototype (Figure 3.6).
SYMPTOMS = [
    "cramps", "headache", "fatigue", "depressed", "abdominal_pain", "mood_swings", "cold",
    "nausea", "bloating", "irritated", "sad", "confused", "cravings", "acne", "insomnia",
    "backaches", "breast_tenderness",
]


class ORM(BaseModel):
    model_config = ConfigDict(from_attributes=True)


# ---------- auth / user ----------
class RegisterIn(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    name: str = Field(min_length=1, max_length=100)


class LoginIn(BaseModel):
    email: EmailStr
    password: str


class TokenOut(BaseModel):
    access_token: str
    token_type: str = "bearer"


class UserOut(ORM):
    user_id: int
    email: str
    name: str
    age: int | None
    avg_cycle_length: int
    avg_period_length: int
    profile_completed: bool
    created_at: datetime


class ProfileIn(BaseModel):
    """First-login profile setup (baselines in the DFD, Figure 3.4)."""

    name: str | None = Field(default=None, min_length=1, max_length=100)
    age: int | None = Field(default=None, ge=8, le=65)
    avg_cycle_length: int | None = Field(default=None, ge=15, le=90)
    avg_period_length: int | None = Field(default=None, ge=1, le=15)
    last_period_start: date | None = None

    @field_validator("last_period_start")
    @classmethod
    def not_future(cls, v: date | None):
        if v and v > date.today():
            raise ValueError("last_period_start cannot be in the future")
        return v


# ---------- cycles ----------
class CycleIn(BaseModel):
    start_date: date
    end_date: date | None = None
    flow_intensity: FlowLevel | None = None

    @model_validator(mode="after")
    def check_dates(self):
        if self.start_date > date.today():
            raise ValueError("start_date cannot be in the future")
        if self.end_date:
            if self.end_date < self.start_date:
                raise ValueError("end_date must be on or after start_date")
            if (self.end_date - self.start_date).days > 15:
                raise ValueError("a period longer than 15 days is not valid; please check the dates")
        return self


class CycleUpdate(BaseModel):
    end_date: date | None = None
    flow_intensity: FlowLevel | None = None


class CycleOut(ORM):
    cycle_id: int
    start_date: date
    end_date: date | None
    cycle_length_days: int | None
    period_duration_days: int | None
    flow_intensity: str | None
    cycle_phase: str | None


# ---------- daily logs ----------
class SymptomIn(BaseModel):
    name: str
    severity: int = Field(default=2, ge=1, le=3)

    @field_validator("name")
    @classmethod
    def known(cls, v: str):
        v = v.strip().lower().replace(" ", "_")
        if v not in SYMPTOMS:
            raise ValueError(f"unknown symptom '{v}'")
        return v


class DailyLogIn(BaseModel):
    flow_intensity: FlowLevel | None = None
    pain_intensity: int | None = Field(default=None, ge=1, le=10)
    mood: Mood | None = None
    notes: str | None = Field(default=None, max_length=1000)
    symptoms: list[SymptomIn] = []


class SymptomOut(ORM):
    symptom_id: int
    symptom_name: str
    severity: int


class DailyLogOut(ORM):
    log_id: int
    cycle_id: int | None
    log_date: date
    flow_intensity: str | None
    pain_intensity: int | None
    mood: str | None
    notes: str | None
    symptoms: list[SymptomOut]
    updated_at: datetime | None = None


# ---------- predictions / dashboard ----------
class PredictionOut(ORM):
    prediction_id: int | None = None
    prediction_start_date: date
    prediction_end_date: date
    ovulation_window_start: date
    ovulation_window_end: date
    predicted_cycle_length: float
    uncertainty_days: int
    confidence_score: float
    method: str


class DashboardOut(BaseModel):
    name: str
    today: date
    cycle_day: int | None
    phase: str | None
    days_until_next_period: int | None
    current_cycle: CycleOut | None
    prediction: PredictionOut | None
    upcoming: list[PredictionOut]
    message: str
    irregular: bool


# ---------- reports ----------
class ReportIn(BaseModel):
    format: Literal["csv", "pdf"] = "csv"
    last_n_cycles: int | None = Field(default=None, ge=1, le=60)
    date_range_start: date | None = None
    date_range_end: date | None = None
    include_symptoms: bool = True
    include_predictions: bool = True

    @model_validator(mode="after")
    def check_range(self):
        if self.date_range_start and self.date_range_end and self.date_range_end < self.date_range_start:
            raise ValueError("date_range_end must be on or after date_range_start")
        return self


class ReportOut(ORM):
    report_id: int
    format: str
    date_range_start: date | None
    date_range_end: date | None
    include_symptoms: bool
    include_predictions: bool
    generated_at: datetime


# ---------- community ----------
class PostIn(BaseModel):
    title: str = Field(min_length=1, max_length=150)
    body: str = Field(min_length=1, max_length=4000)
    anonymous: bool = False


class PostOut(BaseModel):
    post_id: int
    title: str
    body: str
    author: str
    mine: bool
    likes: int
    created_at: datetime
