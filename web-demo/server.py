"""Self-contained web demo server for TravelGuard AI.

Serves the mobile-frame web UI at `/` and mounts the real FastAPI backend
(and SQLite database) at `/api` so there are zero CORS issues and zero
modifications to `backend/` or `mobile/`.

Delete the `web-demo/` folder when the mobile app is ready.
"""
import os
import sys
from pathlib import Path

from fastapi import FastAPI
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles

ROOT = Path(__file__).resolve().parents[1]
BACKEND_DIR = ROOT / "backend"
WEB_DIR = Path(__file__).resolve().parent

sys.path.insert(0, str(BACKEND_DIR))

# Use the same SQLite database as `backend/` regardless of current working directory.
os.environ.setdefault("TG_DB_PATH", str(BACKEND_DIR / "data" / "travelguard.db"))

from app.db import iso, transaction  # noqa: E402
from app.main import create_app  # noqa: E402
from app.security import hash_secret, new_recovery_code  # noqa: E402
from app.seed import seed  # noqa: E402

DEMO_EMAIL = "demo@travelguard.app"
DEMO_PASS = "TravelGuardDemo123!"


def _ensure_demo_user(db_path: str) -> None:
    with transaction(db_path) as conn:
        exists = conn.execute("SELECT 1 FROM users WHERE email=?", (DEMO_EMAIL,)).fetchone()
        if not exists:
            conn.execute(
                "INSERT INTO users(email,name,password_hash,recovery_hash,created_at) "
                "VALUES(?,?,?,?,?)",
                (DEMO_EMAIL, "Demo Traveller", hash_secret(DEMO_PASS),
                 hash_secret(new_recovery_code()), iso()),
            )


def create_demo_app() -> FastAPI:
    api_app = create_app()
    # Ensure sample places/prices and a 1-click demo user exist for the client demo.
    seed(api_app.state.settings.db_path)
    _ensure_demo_user(api_app.state.settings.db_path)

    demo = FastAPI(title="TravelGuard AI Web Demo", docs_url=None, redoc_url=None)
    demo.mount("/api", api_app)
    demo.mount("/static", StaticFiles(directory=str(WEB_DIR)), name="static")

    @demo.get("/")
    def index():
        return FileResponse(WEB_DIR / "index.html")

    return demo
