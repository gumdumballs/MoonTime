"""SQLAlchemy models. Tables and columns follow Figure 3.5 (ERD) of the MoonTime report,
plus MEDICAL_SUMMARY (named in section 3.5) and COMMUNITY_POST (Figure 3.6 prototype)."""
from datetime import date, datetime

from sqlalchemy import (
    Boolean,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from .database import Base


class User(Base):
    __tablename__ = "user"

    user_id: Mapped[int] = mapped_column(Integer, primary_key=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True)
    password_hash: Mapped[str] = mapped_column(String(255))
    name: Mapped[str] = mapped_column(String(100))
    age: Mapped[int | None] = mapped_column(Integer, nullable=True)
    avg_cycle_length: Mapped[int] = mapped_column(Integer, default=28)
    avg_period_length: Mapped[int] = mapped_column(Integer, default=5)
    profile_completed: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())

    cycles: Mapped[list["CycleLog"]] = relationship(back_populates="user", cascade="all, delete-orphan")
    daily_logs: Mapped[list["DailyLog"]] = relationship(back_populates="user", cascade="all, delete-orphan")
    predictions: Mapped[list["Prediction"]] = relationship(back_populates="user", cascade="all, delete-orphan")
    reports: Mapped[list["Report"]] = relationship(back_populates="user", cascade="all, delete-orphan")


class CycleLog(Base):
    __tablename__ = "cycle_log"
    __table_args__ = (UniqueConstraint("user_id", "start_date", name="uq_cycle_user_start"),)

    cycle_id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user.user_id", ondelete="CASCADE"), index=True)
    start_date: Mapped[date] = mapped_column(Date)
    end_date: Mapped[date | None] = mapped_column(Date, nullable=True)  # last day of bleeding
    cycle_length_days: Mapped[int | None] = mapped_column(Integer, nullable=True)  # filled when next cycle starts
    period_duration_days: Mapped[int | None] = mapped_column(Integer, nullable=True)
    flow_intensity: Mapped[str | None] = mapped_column(String(20), nullable=True)  # dominant flow of the period
    cycle_phase: Mapped[str | None] = mapped_column(String(20), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())

    user: Mapped[User] = relationship(back_populates="cycles")
    daily_logs: Mapped[list["DailyLog"]] = relationship(back_populates="cycle")


class DailyLog(Base):
    __tablename__ = "daily_log"
    __table_args__ = (UniqueConstraint("user_id", "log_date", name="uq_daily_user_date"),)

    log_id: Mapped[int] = mapped_column(Integer, primary_key=True)
    cycle_id: Mapped[int | None] = mapped_column(ForeignKey("cycle_log.cycle_id", ondelete="SET NULL"), nullable=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user.user_id", ondelete="CASCADE"), index=True)
    log_date: Mapped[date] = mapped_column(Date)
    pain_intensity: Mapped[int | None] = mapped_column(Integer, nullable=True)  # 1-10
    mood: Mapped[str | None] = mapped_column(String(30), nullable=True)
    flow_intensity: Mapped[str | None] = mapped_column(String(20), nullable=True)
    notes: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now(), onupdate=func.now())

    user: Mapped[User] = relationship(back_populates="daily_logs")
    cycle: Mapped[CycleLog | None] = relationship(back_populates="daily_logs")
    symptoms: Mapped[list["Symptom"]] = relationship(back_populates="log", cascade="all, delete-orphan")


class Symptom(Base):
    __tablename__ = "symptom"

    symptom_id: Mapped[int] = mapped_column(Integer, primary_key=True)
    log_id: Mapped[int] = mapped_column(ForeignKey("daily_log.log_id", ondelete="CASCADE"), index=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user.user_id", ondelete="CASCADE"), index=True)
    symptom_name: Mapped[str] = mapped_column(String(50))
    severity: Mapped[int] = mapped_column(Integer, default=2)  # 1 mild, 2 moderate, 3 severe
    logged_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())

    log: Mapped[DailyLog] = relationship(back_populates="symptoms")


class Prediction(Base):
    __tablename__ = "prediction"

    prediction_id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user.user_id", ondelete="CASCADE"), index=True)
    cycle_id: Mapped[int | None] = mapped_column(ForeignKey("cycle_log.cycle_id", ondelete="SET NULL"), nullable=True)
    prediction_start_date: Mapped[date] = mapped_column(Date)
    prediction_end_date: Mapped[date] = mapped_column(Date)
    ovulation_window_start: Mapped[date] = mapped_column(Date)
    ovulation_window_end: Mapped[date] = mapped_column(Date)
    predicted_cycle_length: Mapped[float] = mapped_column(Float)
    uncertainty_days: Mapped[int] = mapped_column(Integer, default=0)
    confidence_score: Mapped[float] = mapped_column(Float)
    method: Mapped[str] = mapped_column(String(40))
    generated_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())

    user: Mapped[User] = relationship(back_populates="predictions")


class Report(Base):
    __tablename__ = "report"

    report_id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user.user_id", ondelete="CASCADE"), index=True)
    date_range_start: Mapped[date | None] = mapped_column(Date, nullable=True)
    date_range_end: Mapped[date | None] = mapped_column(Date, nullable=True)
    format: Mapped[str] = mapped_column(String(10))  # csv | pdf
    include_symptoms: Mapped[bool] = mapped_column(Boolean, default=True)
    include_predictions: Mapped[bool] = mapped_column(Boolean, default=True)
    generated_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())

    user: Mapped[User] = relationship(back_populates="reports")
    summary: Mapped["MedicalSummary | None"] = relationship(
        back_populates="report", cascade="all, delete-orphan", uselist=False
    )


class MedicalSummary(Base):
    """Snapshot of clinically relevant statistics computed when a report is generated."""

    __tablename__ = "medical_summary"

    summary_id: Mapped[int] = mapped_column(Integer, primary_key=True)
    report_id: Mapped[int] = mapped_column(ForeignKey("report.report_id", ondelete="CASCADE"), unique=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user.user_id", ondelete="CASCADE"), index=True)
    cycles_included: Mapped[int] = mapped_column(Integer)
    avg_cycle_length: Mapped[float | None] = mapped_column(Float, nullable=True)
    cycle_length_sd: Mapped[float | None] = mapped_column(Float, nullable=True)
    shortest_cycle: Mapped[int | None] = mapped_column(Integer, nullable=True)
    longest_cycle: Mapped[int | None] = mapped_column(Integer, nullable=True)
    avg_period_duration: Mapped[float | None] = mapped_column(Float, nullable=True)
    avg_pain: Mapped[float | None] = mapped_column(Float, nullable=True)
    top_symptoms: Mapped[str | None] = mapped_column(String(255), nullable=True)
    irregular: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())

    report: Mapped[Report] = relationship(back_populates="summary")


class CommunityPost(Base):
    __tablename__ = "community_post"

    post_id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user.user_id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(150))
    body: Mapped[str] = mapped_column(Text)
    anonymous: Mapped[bool] = mapped_column(Boolean, default=False)
    likes: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())

    author: Mapped[User] = relationship()
