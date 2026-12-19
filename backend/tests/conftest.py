import sys
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.config import Settings  # noqa: E402
from app.main import create_app  # noqa: E402
from app.seed import seed  # noqa: E402


@pytest.fixture
def settings(tmp_path):
    s = Settings()
    s.db_path = str(tmp_path / "t.db")
    s.rate_per_minute = s.auth_rate_per_minute = 10_000
    s.weather_enabled = False
    return s


@pytest.fixture
def client(settings):
    app = create_app(settings)
    seed(settings.db_path)
    return TestClient(app)


PASSWORD = "correct-horse-battery"


@pytest.fixture
def make_user(client):
    def make(email="a@example.com"):
        r = client.post("/auth/register",
                        json={"email": email, "name": "Asha", "password": PASSWORD})
        assert r.status_code == 201, r.text
        data = r.json()
        data["headers"] = {"Authorization": f"Bearer {data['access_token']}"}
        return data
    return make
