import sqlite3

import pytest

from app import services
from app.db import connect
from app.manage import backup, main
from conftest import PASSWORD

TRIP = {"title": "Day one", "city": "Jaipur", "trip_date": "2026-12-05", "stops": [
    {"name": "City Palace", "start_min": 600, "duration_min": 120},
    {"name": "Lunch", "start_min": 720, "duration_min": 60, "indoor": True},
    {"name": "Train home", "start_min": 900, "duration_min": 60, "fixed": True}]}


def login(client, email="a@example.com", password=PASSWORD):
    return client.post("/auth/login", json={"email": email, "password": password})


def test_auth_flow(client, make_user):
    user = make_user()
    assert client.get("/auth/me", headers=user["headers"]).json()["role"] == "user"
    assert client.post("/auth/register", json={
        "email": "A@example.com", "name": "x", "password": PASSWORD}).status_code == 409
    assert login(client).status_code == 200
    first = client.post("/auth/refresh", json={"refresh_token": user["refresh_token"]})
    assert first.status_code == 200
    # old refresh token and old access token are dead after rotation
    assert client.post("/auth/refresh",
                       json={"refresh_token": user["refresh_token"]}).status_code == 401
    assert client.get("/auth/me", headers=user["headers"]).status_code == 401
    headers = {"Authorization": f"Bearer {first.json()['access_token']}"}
    assert client.post("/auth/logout", headers=headers).status_code == 204
    assert client.get("/auth/me", headers=headers).status_code == 401


def test_passwords_and_tokens_not_stored_in_plain_text(client, make_user, settings):
    user = make_user()
    conn = connect(settings.db_path)
    dumped = "\n".join(conn.iterdump())
    conn.close()
    for secret in (PASSWORD, user["access_token"], user["refresh_token"], user["recovery_code"]):
        assert secret not in dumped


def test_lockout(client, make_user):
    make_user()
    for _ in range(5):
        assert login(client, password="wrong").status_code == 401
    assert login(client).status_code == 429


def test_recovery_reset(client, make_user):
    user = make_user()
    body = {"email": "a@example.com", "recovery_code": user["recovery_code"],
            "new_password": "a-brand-new-password"}
    assert client.post("/auth/reset-password", json=body).status_code == 200
    assert client.get("/auth/me", headers=user["headers"]).status_code == 401
    assert client.post("/auth/reset-password", json=body).status_code == 401  # single use
    assert login(client, password="a-brand-new-password").status_code == 200


def test_validation_does_not_echo_password(client):
    r = client.post("/auth/register",
                    json={"email": "a@b.co", "name": "n", "password": "short-pw"})
    assert r.status_code == 422 and "short-pw" not in r.text


def test_trip_soft_delete_restore_and_isolation(client, make_user, settings):
    a, b = make_user(), make_user("b@example.com")
    trip = client.post("/trips", json=TRIP, headers=a["headers"]).json()
    url = f"/trips/{trip['id']}"
    for call in (client.get(url, headers=b["headers"]),
                 client.delete(url, headers=b["headers"]),
                 client.post(url + "/restore", headers=b["headers"]),
                 client.post(url + "/undo", headers=b["headers"])):
        assert call.status_code == 404
    assert client.get("/trips", headers=b["headers"]).json() == []
    assert client.delete(url, headers=a["headers"]).status_code == 204
    assert client.get("/trips", headers=a["headers"]).json() == []
    assert len(client.get("/trips?deleted=true", headers=a["headers"]).json()) == 1
    assert client.post(url + "/restore", headers=a["headers"]).status_code == 200
    conn = connect(settings.db_path)
    for table in ("trips", "users", "audit_log", "places"):
        with pytest.raises(sqlite3.IntegrityError, match="protected"):
            conn.execute(f"DELETE FROM {table}")
    conn.close()


def test_replan_apply_conflict_undo(client, make_user):
    a = make_user()
    trip = client.post("/trips", json=TRIP, headers=a["headers"]).json()
    url = f"/trips/{trip['id']}"
    proposal = client.post(url + "/replan", headers=a["headers"],
                           json={"kind": "delay", "stop_index": 0, "delay_min": 90}).json()
    assert client.get(url, headers=a["headers"]).json() == trip  # proposal saves nothing
    apply = {"version": proposal["version"], "stops": proposal["stops"], "reason": "delay"}
    new = client.post(url + "/apply", json=apply, headers=a["headers"]).json()
    assert new["version"] == 2 and new["stops"][0]["start_min"] == 690
    assert client.post(url + "/apply", json=apply, headers=a["headers"]).status_code == 409
    undone = client.post(url + "/undo", headers=a["headers"]).json()
    assert undone["stops"] == trip["stops"]


def stop(name, start, length, indoor=False, fixed=False):
    return {"name": name, "start_min": start, "duration_min": length,
            "indoor": indoor, "fixed": fixed}


def test_delay_never_overlaps_fixed_booking():
    stops = [stop("A", 600, 120), stop("B", 720, 120), stop("Train", 900, 60, fixed=True)]
    for delay in range(1, 721, 7):
        for index in range(3):
            plan = services.replan(stops, "delay", index, delay, [])["stops"]
            assert any(s["name"] == "Train" and s["start_min"] == 900 for s in plan)
            for first, second in zip(plan, plan[1:]):
                assert first["start_min"] + first["duration_min"] <= second["start_min"]
            assert all(s["start_min"] + s["duration_min"] <= 1440 for s in plan)


def test_weather_and_closure():
    alt = {"name": "Museum", "minutes": 90, "indoor": 1, "open_min": 540, "close_min": 1020}
    stops = [stop("Fort", 600, 120), stop("Park", 750, 60)]
    result = services.replan(stops, "weather", 0, 0, [alt])
    assert result["stops"][0]["name"] == "Museum" and len(result["warnings"]) == 1
    assert [s["name"] for s in services.replan(stops, "closure", 0, 0, [])["stops"]] == ["Park"]
    assert stops[0]["name"] == "Fort"


def test_fairness():
    assert services.fairness(500, 400, 600, 1)["score"] == 100
    high = services.fairness(1500, 400, 600, 1)
    assert high["score"] == 33 and high["verdict"] == "Potential overcharge"
    assert services.fairness(650, 400, 600, 1)["score"] < 100


def test_explore(client, make_user):
    a = make_user()
    h = a["headers"]
    assert "Jaipur" in client.get("/cities", headers=h).json()
    found = client.get("/recommendations", headers=h, params={
        "city": "jaipur", "minutes": 180, "budget": 500, "start_min": 660, "group": 2,
        "interests": "history,culture"}).json()
    assert found and all(p["total_cost"] <= 500 and p["minutes"] <= 180 for p in found)
    price = client.get("/prices?city=Jaipur", headers=h).json()[0]
    check = client.post("/prices/check", headers=h,
                        json={"price_id": price["id"], "quoted": 1500}).json()
    assert check["is_sample"] and check["score"] < 100
    place = found[0]["id"]
    url = f"/places/{place}/crowd"
    assert client.post(url, headers=h, json={"level": 5}).status_code == 201
    assert client.post(url, headers=h, json={"level": 1}).status_code == 429
    data = client.get(url + "?day=2026-12-05", headers=h).json()
    assert data["reported_now"]["level"] == 100 and data["best_hour"] is not None


def test_admin_permissions(client, make_user, settings, monkeypatch):
    user, admin = make_user(), make_user("admin@example.com")
    price = {"city": "Goa", "service": "Taxi", "unit": "ride", "low": 100, "high": 200}
    assert client.post("/admin/prices", json=price, headers=user["headers"]).status_code == 403
    assert client.get("/admin/audit", headers=user["headers"]).status_code == 403
    monkeypatch.setenv("TG_DB_PATH", settings.db_path)
    assert main(["make-admin", "admin@example.com"]) == 0
    h = admin["headers"]
    new = client.post("/admin/prices", json=price, headers=h).json()["id"]
    assert client.delete(f"/admin/prices/{new}", headers=h).status_code == 204
    assert client.get("/prices?city=Goa", headers=h).json() == []
    assert client.post(f"/admin/prices/{new}/restore", headers=h).status_code == 204
    assert len(client.get("/prices?city=Goa", headers=h).json()) == 1
    me = client.get("/auth/me", headers=user["headers"]).json()["id"]
    assert client.post(f"/admin/users/{me}/active", json={"active": False},
                       headers=h).status_code == 204
    assert client.get("/auth/me", headers=user["headers"]).status_code == 401
    assert login(client).status_code == 401


def test_export_and_account_erasure(client, make_user, settings):
    a, b = make_user(), make_user("b@example.com")
    client.post("/trips", json=TRIP, headers=a["headers"])
    client.post("/trips", json=TRIP, headers=b["headers"])
    assert len(client.get("/auth/export", headers=a["headers"]).json()["trips"]) == 1
    url = "/auth/delete-account"
    assert client.post(url, json={"password": "nope"}, headers=a["headers"]).status_code == 403
    assert client.post(url, json={"password": PASSWORD}, headers=a["headers"]).status_code == 204
    assert login(client).status_code == 401
    assert len(client.get("/trips", headers=b["headers"]).json()) == 1
    conn = connect(settings.db_path)
    assert conn.execute("SELECT COUNT(*) FROM erase_unlock").fetchone()[0] == 0
    conn.close()


def test_backup_keeps_data(client, make_user, settings, tmp_path):
    make_user()
    first = backup(settings.db_path, str(tmp_path / "b"))
    second = backup(settings.db_path, str(tmp_path / "b"))
    assert first != second
    copy = sqlite3.connect(first)
    assert copy.execute("SELECT COUNT(*) FROM users").fetchone()[0] == 1
    copy.close()


def test_limits_and_headers(client, settings):
    r = client.get("/health")
    assert r.headers["x-content-type-options"] == "nosniff"
    assert client.get("/docs").status_code == 404
    assert client.post("/auth/login", content=b"x" * 70_000).status_code == 413
    settings.auth_rate_per_minute = 3
    codes = [client.post("/auth/login", json={}).status_code for _ in range(8)]
    assert 429 in codes


def test_sql_injection_is_inert(client, make_user):
    h = make_user()["headers"]
    assert client.get("/places", params={"city": "x' OR '1'='1"}, headers=h).json() == []


def test_templates_expenses_and_safety(client, make_user):
    a, b = make_user(), make_user("other@example.com")
    h = a["headers"]
    templates = client.get("/trips/templates", headers=h).json()
    assert len(templates) >= 3 and templates[0]["stops"]
    trip = client.post("/trips", json=TRIP, headers=h).json()
    exp = client.post(f"/trips/{trip['id']}/expenses",
                      json={"title": "Auto ride", "category": "transport", "amount": 150},
                      headers=h)
    assert exp.status_code == 201
    eid = exp.json()["id"]
    assert len(client.get(f"/trips/{trip['id']}/expenses", headers=h).json()) == 1
    assert client.get(f"/trips/{trip['id']}/expenses", headers=b["headers"]).status_code == 404
    assert client.delete(f"/trips/{trip['id']}/expenses/{eid}", headers=h).status_code == 204
    assert client.get(f"/trips/{trip['id']}/expenses", headers=h).json() == []
    safety = client.get("/safety?city=Jaipur", headers=h).json()
    assert any(e["number"] == "112" for e in safety["emergency"]) and safety["phrases"]


def test_autobuild_checklist_and_price_reports(client, make_user):
    h = make_user()["headers"]
    built = client.post("/trips/auto-build", json={
        "city": "Jaipur", "trip_date": "2026-12-06", "group_name": "Golden Triangle",
        "start_min": 540, "end_min": 1080, "budget": 1000, "interests": ["history"],
    }, headers=h)
    assert built.status_code == 201
    trip = built.json()
    assert trip["group_name"] == "Golden Triangle" and len(trip["stops"]) >= 2

    items = client.get(f"/trips/{trip['id']}/checklist?rain_likely=true", headers=h).json()
    assert any("Umbrella" in i["item"] for i in items)
    toggled = client.post(f"/trips/{trip['id']}/checklist/{items[0]['id']}/toggle", headers=h).json()
    assert toggled["done"] == 1
    added = client.post(f"/trips/{trip['id']}/checklist", json={"item": "Sunglasses"}, headers=h).json()
    assert client.delete(f"/trips/{trip['id']}/checklist/{added['id']}", headers=h).status_code == 204

    price_id = client.get("/prices?city=Jaipur", headers=h).json()[0]["id"]
    rep = client.post(f"/prices/{price_id}/report", json={"paid": 140}, headers=h).json()
    assert rep["community_avg"] == 140 and rep["report_count"] == 1
    guide = client.get("/prices/guide", headers=h).json()
    assert "USD" in guide["rates_to_inr"] and guide["tipping"]
