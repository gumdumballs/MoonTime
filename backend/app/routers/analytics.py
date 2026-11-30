from fastapi import APIRouter, Depends
from fastapi.responses import Response
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import reports, services
from ..database import get_db
from ..models import Report, User
from ..schemas import DashboardOut, PredictionOut, ReportIn, ReportOut
from ..security import get_current_user

router = APIRouter(tags=["predictions, insights & reports"])


@router.get("/dashboard", response_model=DashboardOut)
def dashboard(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return services.dashboard(db, user)


@router.get("/predictions", response_model=list[PredictionOut])
def predictions(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return [services.forecast_to_dict(f) for f in services.run_forecast(db, user)]


@router.get("/insights")
def insights(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return services.insights(db, user)


@router.post("/reports", responses={200: {"content": {"text/csv": {}, "application/pdf": {}}}})
def generate_report(body: ReportIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    """Generate a clinical-ready report and return the file (CSV or PDF)."""
    services.run_forecast(db, user)
    report, data = reports.build_report(db, user, body)
    stamp = report.generated_at.strftime("%Y%m%d")
    if body.format == "pdf":
        content, media, ext = reports.to_pdf(user, report, data), "application/pdf", "pdf"
    else:
        content, media, ext = reports.to_csv(user, report, data).encode("utf-8-sig"), "text/csv", "csv"
    return Response(
        content,
        media_type=media,
        headers={
            "Content-Disposition": f'attachment; filename="moontime-report-{stamp}.{ext}"',
            "X-Report-Id": str(report.report_id),
        },
    )


@router.get("/reports", response_model=list[ReportOut])
def report_history(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return list(db.scalars(select(Report).where(Report.user_id == user.user_id).order_by(Report.generated_at.desc())))
