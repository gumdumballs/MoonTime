# MoonTime — Smart Menstrual Cycle Tracking & Wellness App

Implementation of FYP **17084D** (IIUM, KICT), built from the final report: Flutter mobile app,
Python (FastAPI) backend with MySQL, and an AI prediction engine.

```
moontime/
├── backend/            FastAPI API + prediction engine + reports        (Python 3.11+)
│   ├── app/
│   │   ├── models.py        tables from the ERD (Figure 3.5) + MEDICAL_SUMMARY + COMMUNITY_POST
│   │   ├── ml/engine.py     Smart Predictions Engine (moving average, SD, regression, ML blend)
│   │   ├── ml/train.py      trains/evaluates the gradient-boosting cycle model
│   │   ├── reports.py       clinical-ready CSV and PDF reports
│   │   ├── services.py      dashboard, insights, cycle bookkeeping
│   │   └── routers/         auth, tracking (+offline sync), analytics, community
│   ├── database/schema.sql  MySQL DDL
│   ├── scripts/seed_demo.py demo account with 8 months of data
│   └── tests/               17 pytest tests (engine + API)
├── mobile/             Flutter app (Android / iOS)
│   ├── lib/screens/         Home, Log (Symptom Patterns), Insights, Export, Community, Profile
│   ├── lib/state/           AppState: offline-first cache + sync queue
│   └── lib/services/        REST client, local cache/outbox, on-device fallback predictor
├── demo/index.html     browser demo of the app (no install needed)
└── docker-compose.yml  MySQL + API in one command
```

## How the report maps to the code

| Report requirement | Where |
|---|---|
| Obj. 1 – symptom & mood logging, phase visualisation | `mobile/lib/screens/log_screen.dart`, `home_screen.dart`, `insights_screen.dart`; `GET /insights` |
| Obj. 2 – AI prediction for irregular cycles | `backend/app/ml/engine.py`, `train.py`; `GET /dashboard`, `GET /predictions` |
| Obj. 3 – clinical-ready export (CSV; PDF from Scope 1.4) | `backend/app/reports.py`; `POST /reports`; `export_screen.dart` |
| Secure auth with tokens | bcrypt password hashes + JWT bearer tokens; token kept in Keychain/Keystore (`flutter_secure_storage`) |
| Offline caching (section 3.4, user-review pain point) | `local_store.dart` outbox → idempotent `POST /sync`; `local_predictor.dart` keeps predictions working offline |
| Validation & error prompts (Figure 3.3) | `schemas.py` (dates, ranges, overlaps), mirrored in `app_state.dart` |
| ERD (Figure 3.5) | `models.py`, `database/schema.sql` |
| Community & Profile (Figure 3.6 prototype) | `routers/community.py`, `community_screen.dart`, `profile_screen.dart` |

## 1. Run the backend

```bash
cd backend
python -m venv .venv && source .venv/bin/activate      # Windows: .venv\Scripts\activate
pip install -r requirements.txt
python -m scripts.seed_demo        # optional demo user: demo@moontime.app / moontime123
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Open http://localhost:8000/docs for the interactive API documentation (Swagger).
By default it uses SQLite (`moontime.db`) so it works with zero setup.

**With MySQL:** copy `.env.example` to `.env`, set `MOONTIME_DATABASE_URL`, and optionally run
`database/schema.sql` (tables are also created automatically on start). Or run everything with Docker:

```bash
docker compose up --build          # MySQL on 3306, API on 8000
docker compose exec api python -m scripts.seed_demo
```

Tests: `cd backend && pytest`

## 2. Run the mobile app

Requires Flutter 3.27+.

mobile\android\app\src\main\AndroidManifest.xml
<application
    android:usesCleartextTraffic="true" //add this
    android:label="..."
   
   lib\state\app_state.dart, delete first line

```bash
cd mobile
flutter create --platforms=android,ios .
flutter pub get
flutter analyze
bash setup_platforms.sh            # creates android/ & ios/, allows HTTP to your dev server, pub get
flutter run                        # Android emulator reaches your PC's backend at 10.0.2.2:8000
# Physical phone on the same Wi-Fi:
flutter run --dart-define=API_URL=http://<your-PC-IP>:8000
```

Sign in with the demo account, or register and complete the first-login profile.

## 3. The prediction engine (for Chapter 4)

1. **Cycle lengths** are computed from consecutive period start dates. Cycles of about twice the
   median and over 45 days are down-weighted, since they usually mean a period was not logged.
2. **Exponentially weighted moving average** (α = 0.35) so recent cycles count more.
3. **Trend line**: least-squares slope over the last 6 cycles (clipped to ±1 day/cycle).
4. **Cold start**: blended with the user's stated usual length, weight n/(n+2), so early
   predictions are not driven by one cycle.
5. **ML model**: a gradient-boosting regressor (features: last 3 lengths, mean, SD, EWMA, slope, count)
   is averaged with the statistical estimate once there are ≥3 cycles (`method = "hybrid-ml"`).
6. **Uncertainty & confidence** from the standard deviation of cycle lengths; shown as "±N days" and a %.
7. **Ovulation** ≈ 14 days before the predicted period; fertile window = ovulation −5 to +1 days.
8. **Irregularity flag**: SD > 7 days, a recent range > 9 days, or ≥2 recent cycles outside 21–35 days.
   The app suggests discussing it with a doctor and never presents it as a diagnosis.

Current results on held-out synthetic users (`python -m app.ml.train`):

| Method | MAE (days) |
|---|---|
| Calendar average (typical apps) | 4.08 |
| MoonTime adaptive statistical | 3.93 |
| MoonTime hybrid (statistical + ML) | 3.84 |

These figures come from **synthetic** data generated in `train.py`. Before reporting accuracy in the
final report, retrain on real cycle data: `python -m app.ml.train --csv cycles.csv` (columns `user_id,start_date`).
An LSTM, as discussed in Chapter 2, can replace the gradient-boosting model behind the same
`feature_vector` / `predict` interface once enough real sequences are available.

## API summary

| Method | Path | Purpose |
|---|---|---|
| POST | `/auth/register`, `/auth/login` | returns JWT |
| GET/PUT/DELETE | `/me`, `/me/profile` | account, first-login baselines, erase account and data |
| GET/POST/PATCH/DELETE | `/cycles` | period start/end (upsert by start date) |
| GET/PUT/DELETE | `/logs/{date}` | daily flow, pain, mood, notes, symptoms (upsert by date) |
| POST | `/sync` | replay offline changes in one batch |
| GET | `/dashboard`, `/predictions`, `/insights` | predictions, phase, trends, tips |
| POST/GET | `/reports` | generate CSV/PDF (returns the file) / history |
| GET/POST | `/community/posts` (+ `/like`, DELETE) | discussion board |

## Notes

- The Flutter code was written without a Flutter toolchain available, so run `flutter analyze` after
  `setup_platforms.sh` and fix anything your Flutter version flags.
- `setup_platforms.sh` enables plain HTTP for local development only. Use HTTPS and a strong
  `MOONTIME_JWT_SECRET` for any real deployment.
- MoonTime gives informational insights, not medical diagnoses.
