from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .config import get_settings
from .database import Base, engine
from .routers import analytics, auth, community, tracking

settings = get_settings()

# Creates tables on first run. For MySQL you can instead run database/schema.sql.
Base.metadata.create_all(bind=engine)

app = FastAPI(
    title=settings.app_name,
    version="1.0.0",
    description="Backend for MoonTime: smart menstrual cycle tracking and wellness (FYP 17084D).",
)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["Content-Disposition", "X-Report-Id"],
)

app.include_router(auth.router)
app.include_router(tracking.router)
app.include_router(analytics.router)
app.include_router(community.router)


@app.get("/health", tags=["meta"])
def health():
    return {"status": "ok"}
