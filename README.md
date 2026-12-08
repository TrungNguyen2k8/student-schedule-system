# Student Schedule System

Offline-first student schedule manager combining a **FastAPI + SQLite (WAL)** backend (with optional **HCMUT MyBK** Playwright scraping, JSON snapshot diffing, and an **Admin Web Dashboard**) and a **Flutter Android** client featuring a real-time **Day / Week / Month** timetable (`05:00`–`22:10`) and a **Two-Tier Native Android Alarm** system.

---

## Architecture

```text
student-schedule-system/
├── backend/                     # FastAPI + SQLite (WAL) + Playwright scraper + Admin UI
│   ├── app/
│   │   ├── main.py              # FastAPI lifespan, DB init, admin seeding, CORS, routers
│   │   ├── config.py            # Environment settings & persisted SECRET_KEY / FERNET_KEY
│   │   ├── database.py          # SQLAlchemy engine with SQLite WAL pragmas
│   │   ├── models.py            # User, UniqueLoginEmail, Schedule, SyncLog
│   │   ├── schemas.py           # Pydantic v2 request/response DTOs
│   │   ├── security.py          # bcrypt hashing, PyJWT auth, Fernet encryption, unique email tracking
│   │   ├── routers/
│   │   │   ├── auth.py          # Register, login, profile, HCMUT credential linking
│   │   │   ├── schedules.py     # CRUD, single-week deletion, offline-first /sync
│   │   │   └── admin.py         # Cookie-auth /admin dashboard, CSV/XLSX templates & bulk import
│   │   └── scraper/
│   │       ├── parser.py        # ISO 8601 week/year math, weekday mapping, MyBK row parser
│   │       ├── mybk_scraper.py  # Headless Chromium Playwright scraper for MyBK
│   │       └── snapshot.py      # Canonical JSON snapshot diffing (schedules_<user_id>.json)
│   ├── data/                    # SQLite DB (*.db*) & snapshots/ (gitignored)
│   ├── tests/                   # pytest suite
│   ├── requirements.txt
│   └── run_server.ps1           # Windows PowerShell launcher (venv + LAN IP printout)
├── mobile_app/                  # Flutter Android app (EN / VI, Light / Dark)
│   ├── android/                 # Gradle v2 + native Kotlin Two-Tier Alarm receivers & service
│   └── lib/
│       ├── core/                # AppTheme & IsoCalendar (ISO 8601 week/year & T1..T17 helpers)
│       ├── data/                # sqflite local DB, flutter_secure_storage, HTTP API client
│       ├── l10n/                # English (app_en.arb) & Vietnamese (app_vi.arb)
│       ├── services/            # AuthService (auto-login), SyncService, AlarmService
│       └── presentation/        # ScheduleProvider, Login/Register/Home screens, Account & modals
└── .github/workflows/
    └── build_apk.yml            # CI: Python pytest + Flutter analyze/test + APK build & tag release
```

### Key Design Highlights
- **Offline-First & Auto-Sync**: The Android app loads schedules immediately from local `sqflite`, authenticates silently using credentials in `flutter_secure_storage`, and automatically syncs dirty changes + server updates on launch (falling back cleanly to offline cached mode when the server is unreachable).
- **Snapshot Diffing**: Each MyBK scrape builds a canonical JSON snapshot (`backend/data/snapshots/schedules_<user_id>.json`). Manual courses and per-subject reminder settings are preserved across MyBK updates, and `schedule_version` increments only when the canonical schedule changes.
- **ISO 8601 Calendar Accuracy**: Both backend and mobile use ISO 8601 weeks (`fromisocalendar`, where Week 1 contains Jan 4), handle cross-year semesters (e.g. Semester `20261` weeks `< 20` resolve to `2027`), and map Sunday (`8` / `CN` / `Chủ nhật`) to ISO weekday `7`.

---

## Backend PC Setup

### Prerequisites
- **Python 3.12** (3.11+ compatible)
- **Windows PowerShell** (for `run_server.ps1`) or a standard terminal

### Quick Start (Windows PowerShell)

```powershell
cd D:\student-schedule-system\backend
.\run_server.ps1
```

`run_server.ps1` automatically:
1. Activates `.venv\` if present, or creates `.venv\`, installs `requirements.txt`, and installs Playwright's `chromium` browser.
2. Detects and prints your PC's local **LAN IPv4 addresses** (e.g. `http://192.168.1.50:8000`) plus the Android emulator URL (`http://10.0.2.2:8000`).
3. Starts Uvicorn on `0.0.0.0:8000`.

### Manual Setup (Any OS)

```bash
cd backend
python -m venv .venv

# Windows:
.venv\Scripts\activate
# Linux / macOS:
source .venv/bin/activate

pip install -r requirements.txt
playwright install chromium   # Required for MyBK scraping
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

> **Windows Firewall Note**: If your physical Android phone cannot reach `http://<LAN_IP>:8000`, allow inbound TCP port `8000` in Windows Defender Firewall on your Private network profile.

### Environment Variables (Optional)
Create `backend/.env` to override defaults in `backend/app/config.py`:

| Variable | Default | Description |
|---|---|---|
| `DATABASE_URL` | `sqlite:///./data/schedule.db` | SQLite database path (WAL mode enabled automatically) |
| `SNAPSHOTS_DIR` | `./data/snapshots` | Directory for per-user MyBK JSON snapshots |
| `SECRET_KEY` | Auto-generated in `data/.secret_key` | JWT signing secret |
| `FERNET_KEY` | Auto-generated in `data/.fernet_key` | Fernet key for encrypting stored HCMUT passwords |
| `ADMIN_EMAIL` | `admin@schedule.local` | Seeded admin login email |
| `ADMIN_PASSWORD` | `Admin@123456` | Seeded admin login password |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | `43200` | JWT lifetime (30 days) |

### Running Backend Tests

```bash
cd backend
pytest -v
```

### Admin Dashboard (`/admin`)
Open **`http://127.0.0.1:8000/admin`** in your browser.
- **Default Admin Credentials**:
  - **Email**: `admin@schedule.local`
  - **Password**: `Admin@123456`
  *(Override `ADMIN_EMAIL` and `ADMIN_PASSWORD` before first startup, or change them for production deployments.)*
- **Dashboard Capabilities**:
  - View the **Unique Logged-In Emails** analytics table (`email`, first/last login timestamps, login count, last `device_id`) and registered users list.
  - Download pre-formatted **CSV** (`/admin/template.csv`) or **XLSX** (`/admin/template.xlsx`) templates.
  - **Bulk Import Schedules** (`POST /admin/import`): upload `.csv` or `.xlsx` files with columns:
    `user_email,semester,course_code,subject_name,room,group_section,instructor,credits,day_of_week,periods,start_time,end_time,specific_weeks`
    Imported rows are saved with `source='admin_import'` and automatically bump the target student's `schedule_version` so their app picks up changes on next sync.

---

## Android App Setup & Two-Tier Alarm Permissions

### Building Locally
From `mobile_app/`:

```bash
flutter pub get
flutter gen-l10n
flutter analyze
flutter test
flutter build apk --release
```

The release APK is generated at:
`mobile_app/build/app/outputs/flutter-apk/app-release.apk`

### Connecting to the Backend
1. Open the app and register or sign in (the **Server URL** can be set on the login/register screen or edited anytime via the top-left **Account** icon):
   - **Android Emulator**: `http://10.0.2.2:8000`
   - **Physical Phone on the same Wi-Fi**: `http://<YOUR_PC_LAN_IP>:8000` (as printed by `backend/run_server.ps1`)
2. *(Optional)* Open the **Account** sheet to link your **HCMUT MyBK** username & password for automatic timetable scraping and sync.

### Two-Tier Alarm System & Required Permissions
Reminders can be toggled per subject (default lead time: **60 minutes**, customizable in each class detail modal).

1. **Tier 1 (Initial Reminder)**: Fires at `class_start - reminder_lead_minutes` via `AlarmManager.setAlarmClock` (bypassing Android Doze mode). Posts a high-priority notification with an **Acknowledge / Dismiss Alarm** action.
2. **Tier 2 (Escalation — 10 minutes later)**: If Tier 1 is not acknowledged within 10 minutes, `AlarmRingingService` starts in the foreground with looping alarm audio + vibration and launches `FullScreenAlarmActivity` over the lock screen with **Dismiss** and **Snooze (5m)** controls.

To ensure alarms fire reliably on Android 12–15+:
- **Notifications (`POST_NOTIFICATIONS`)**: Allow notifications when prompted (Android 13+).
- **Alarms & Reminders (`SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`)**: Grant **Alarms & reminders** permission if prompted (or via **Account → Alarm Permissions**).
- **Full-Screen Notifications (`USE_FULL_SCREEN_INTENT`)**: On Android 14+, verify *Settings → Apps → Special app access → Full screen notifications* is enabled so Tier 2 displays over the lock screen.
- **Battery Optimization (Important)**: Set the app's battery usage to **Unrestricted** (*Settings → Apps → Student Schedule → Battery → Unrestricted*). On OEM skins (Xiaomi MIUI/HyperOS, Samsung One UI, OPPO/Realme ColorOS, Vivo FuntouchOS), also enable **Autostart** / exclude from background app killing so scheduled alarms and post-reboot `BootReceiver` restoration are never suppressed.

---

## GitHub Actions APK CI/CD & Tag Releases

Workflow file: [`.github/workflows/build_apk.yml`](.github/workflows/build_apk.yml)

### Triggers
- `push` to `main`, `master`, or tags matching `v*`
- `pull_request`
- `workflow_dispatch` (manual trigger from the GitHub Actions tab)

### Jobs
1. **`backend-tests`** (`ubuntu-latest`): Sets up Python 3.12, installs `backend/requirements.txt`, and runs `pytest -v` in `backend/`.
2. **`build-android-apk`** (`ubuntu-latest`, depends on `backend-tests`): Sets up Java 17 (`temurin`) and Flutter (`stable`), runs `flutter pub get`, `flutter gen-l10n`, `flutter analyze`, `flutter test`, builds `app-release.apk`, and uploads it as the `app-release-apk` workflow artifact.

### Optional Release Signing Secrets
If `KEYSTORE_BASE64` is **not** configured, Gradle falls back to debug signing so CI builds still succeed out of the box. For signed production releases, configure these **Repository Secrets** in GitHub (*Settings → Secrets and variables → Actions*):

| Secret Name | Description |
|---|---|
| `KEYSTORE_BASE64` | Base64-encoded `.jks` keystore file |
| `KEYSTORE_PASSWORD` | Keystore password (`storePassword`) |
| `KEY_ALIAS` | Key alias inside the `.jks` (`keyAlias`) |
| `KEY_PASSWORD` | Key password (`keyPassword`) |

Encode your keystore to Base64:
```powershell
# PowerShell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("release.jks")) | Set-Clipboard
```
```bash
# Linux / macOS
base64 -w0 release.jks
```

### Publishing a GitHub Release
Push a version tag starting with `v` to automatically create/update a GitHub Release with `app-release.apk` attached:

```bash
git tag v1.0.0
git push origin v1.0.0
```
