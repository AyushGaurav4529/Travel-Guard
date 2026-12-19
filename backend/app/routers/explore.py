from datetime import date, timedelta

from fastapi import APIRouter, Depends, HTTPException, Query

from .. import services
from ..db import audit, iso, now
from ..deps import current_user, read_db, write_db
from ..schemas import CATEGORIES, CrowdReport, PriceReportIn, QuoteCheck

router = APIRouter(tags=["explore"])


def recent_reports(conn, place_id: int) -> list[int]:
    since = iso(now() - timedelta(hours=2))
    return [r[0] for r in conn.execute(
        "SELECT level FROM crowd_reports WHERE place_id=? AND created_at>?", (place_id, since))]


def live_place(conn, place_id: int) -> dict:
    row = conn.execute("SELECT * FROM places WHERE id=? AND deleted_at IS NULL",
                       (place_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "Place not found")
    return dict(row)


@router.get("/cities")
def cities(user=Depends(current_user), conn=Depends(read_db)):
    return [r[0] for r in conn.execute(
        "SELECT city FROM places WHERE deleted_at IS NULL UNION "
        "SELECT city FROM prices WHERE deleted_at IS NULL ORDER BY 1")]


@router.get("/places")
def places(city: str = Query(max_length=60), user=Depends(current_user), conn=Depends(read_db)):
    return [dict(r) for r in conn.execute(
        "SELECT * FROM places WHERE lower(city)=lower(?) AND deleted_at IS NULL ORDER BY name",
        (city,))]


@router.get("/recommendations")
def recommendations(city: str = Query(max_length=60),
                    minutes: int = Query(ge=15, le=1440),
                    budget: int = Query(ge=0, le=10_000_000),
                    start_min: int = Query(ge=0, le=1439),
                    group: int = Query(default=1, ge=1, le=50),
                    interests: str = Query(default="", max_length=200),
                    rain: bool = False,
                    user=Depends(current_user), conn=Depends(read_db)):
    wanted = {i for i in interests.split(",") if i in CATEGORIES}
    rows = [dict(r) for r in conn.execute(
        "SELECT * FROM places WHERE lower(city)=lower(?) AND deleted_at IS NULL", (city,))]
    return services.recommend(rows, minutes, budget, wanted, group, start_min, rain)


def _price_stats(conn, price_id: int) -> tuple[int | None, int]:
    row = conn.execute(
        "SELECT AVG(paid), COUNT(*) FROM price_reports WHERE price_id=?", (price_id,)
    ).fetchone()
    count = row[1] or 0
    avg = round(row[0]) if count and row[0] is not None else None
    return avg, count


@router.get("/prices")
def prices(city: str = Query(max_length=60), user=Depends(current_user), conn=Depends(read_db)):
    rows = [dict(r) for r in conn.execute(
        "SELECT * FROM prices WHERE lower(city)=lower(?) AND deleted_at IS NULL ORDER BY service",
        (city,))]
    for r in rows:
        avg, count = _price_stats(conn, r["id"])
        r["community_avg"] = avg
        r["report_count"] = count
    return rows


@router.get("/prices/guide")
def price_guide(user=Depends(current_user)):
    return services.CURRENCY_GUIDE


@router.post("/prices/check")
def check_price(body: QuoteCheck, user=Depends(current_user), conn=Depends(read_db)):
    row = conn.execute("SELECT * FROM prices WHERE id=? AND deleted_at IS NULL",
                       (body.price_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "Price reference not found")
    result = services.fairness(body.quoted, row["low"], row["high"], body.quantity)
    avg, count = _price_stats(conn, body.price_id)
    return {**result, "is_sample": bool(row["is_sample"]),
            "community_avg": avg, "report_count": count}


@router.post("/prices/{price_id}/report", status_code=201)
def report_price(price_id: int, body: PriceReportIn, user=Depends(current_user),
                 tx=Depends(write_db)):
    with tx() as conn:
        row = conn.execute("SELECT 1 FROM prices WHERE id=? AND deleted_at IS NULL",
                           (price_id,)).fetchone()
        if row is None:
            raise HTTPException(404, "Price reference not found")
        conn.execute("INSERT INTO price_reports(price_id,user_id,paid,created_at) VALUES(?,?,?,?)",
                     (price_id, user["id"], body.paid, iso()))
        audit(conn, user["id"], "price_report", str(price_id))
        avg, count = _price_stats(conn, price_id)
    return {"community_avg": avg, "report_count": count}


@router.get("/places/{place_id}/crowd")
def crowd(place_id: int, day: date, user=Depends(current_user), conn=Depends(read_db)):
    place = live_place(conn, place_id)
    reports = recent_reports(conn, place_id)
    weekend = day.weekday() >= 5
    hours = []
    for hour in range(24):
        minute = hour * 60
        if place["open_min"] <= minute < place["close_min"]:
            value = services.crowd_estimate(place, minute, weekend, [])
            hours.append({"hour": hour, "level": value, "label": services.crowd_label(value)})
    best = min(hours, key=lambda h: (h["level"], h["hour"]), default=None)
    current = None
    if reports:
        average = round((sum(reports) / len(reports) - 1) * 25)
        current = {"level": average, "label": services.crowd_label(average),
                   "reports": len(reports)}
    return {"hours": hours, "best_hour": best["hour"] if best else None,
            "reported_now": current, "is_estimate": True}


@router.post("/places/{place_id}/crowd", status_code=201)
def report_crowd(place_id: int, body: CrowdReport, user=Depends(current_user),
                 tx=Depends(write_db)):
    with tx() as conn:
        live_place(conn, place_id)
        since = iso(now() - timedelta(minutes=30))
        if conn.execute("SELECT 1 FROM crowd_reports WHERE place_id=? AND user_id=? "
                        "AND created_at>?", (place_id, user["id"], since)).fetchone():
            raise HTTPException(429, "You reported this place recently")
        conn.execute("INSERT INTO crowd_reports(place_id,user_id,level,created_at) "
                     "VALUES(?,?,?,?)", (place_id, user["id"], body.level, iso()))
        audit(conn, user["id"], "crowd_report", str(place_id))
    return {"ok": True}


@router.get("/safety")
def safety(city: str = Query(default="", max_length=60), user=Depends(current_user)):
    return services.safety_info(city)
