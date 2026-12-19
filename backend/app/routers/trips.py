import json

from fastapi import APIRouter, Depends, HTTPException, Request

from .. import services, weather
from ..db import audit, iso, trip_out
from ..deps import current_user, read_db, write_db
from ..schemas import (ApplyPlan, AutoBuildIn, ChecklistIn, Disruption,
                       ExpenseIn, TripIn, TripUpdate)

router = APIRouter(prefix="/trips", tags=["trips"])


def owned(conn, trip_id: int, user_id: int, deleted: bool = False):
    row = conn.execute("SELECT * FROM trips WHERE id=? AND user_id=?",
                       (trip_id, user_id)).fetchone()
    if row is None or bool(row["deleted_at"]) != deleted:
        raise HTTPException(404, "Trip not found")
    return row


def dump(stops) -> str:
    return json.dumps(sorted((s.model_dump() for s in stops), key=lambda s: s["start_min"]))


def save_stops(conn, row, version: int, stops_json: str, reason: str):
    """Keep the previous plan as a revision, then write the new one."""
    if row["version"] != version:
        raise HTTPException(409, "This trip changed on another device. Refresh and try again.")
    conn.execute("INSERT INTO trip_revisions(trip_id,version,stops,reason,created_at) "
                 "VALUES(?,?,?,?,?)",
                 (row["id"], row["version"], row["stops"], reason, iso()))
    conn.execute("UPDATE trips SET stops=?, version=version+1 WHERE id=?",
                 (stops_json, row["id"]))


def fetch(conn, trip_id: int) -> dict:
    return trip_out(conn.execute("SELECT * FROM trips WHERE id=?", (trip_id,)).fetchone())


@router.get("")
def list_trips(deleted: bool = False, user=Depends(current_user), conn=Depends(read_db)):
    clause = "IS NOT NULL" if deleted else "IS NULL"
    rows = conn.execute(f"SELECT * FROM trips WHERE user_id=? AND deleted_at {clause} "
                        "ORDER BY trip_date, id", (user["id"],))
    return [trip_out(r) for r in rows]


@router.post("", status_code=201)
def create(body: TripIn, user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        count = conn.execute("SELECT COUNT(*) FROM trips WHERE user_id=?",
                             (user["id"],)).fetchone()[0]
        if count >= 500:
            raise HTTPException(400, "Trip limit reached")
        trip_id = conn.execute(
            "INSERT INTO trips(user_id,title,city,trip_date,group_name,stops,created_at) "
            "VALUES(?,?,?,?,?,?,?)",
            (user["id"], body.title, body.city, body.trip_date.isoformat(),
             body.group_name, dump(body.stops), iso())).lastrowid
        audit(conn, user["id"], "trip_created", str(trip_id))
        return fetch(conn, trip_id)


@router.get("/templates")
def templates(user=Depends(current_user)):
    return services.TRIP_TEMPLATES


@router.post("/auto-build", status_code=201)
def auto_build(body: AutoBuildIn, user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        count = conn.execute("SELECT COUNT(*) FROM trips WHERE user_id=?",
                             (user["id"],)).fetchone()[0]
        if count >= 500:
            raise HTTPException(400, "Trip limit reached")
        places = [dict(r) for r in conn.execute(
            "SELECT * FROM places WHERE lower(city)=lower(?) AND deleted_at IS NULL",
            (body.city,))]
        if not places:
            raise HTTPException(404, f"No places found for {body.city}")
        wanted = {i for i in body.interests if i in ("history", "culture", "nature",
                                                     "food", "shopping", "adventure", "spiritual")}
        stops = services.auto_build_itinerary(
            places, body.start_min, body.end_min, body.budget, wanted, body.rain)
        if not stops:
            raise HTTPException(400, "No places fit that time window and budget")
        title = body.title.strip() or f"{body.city} Day Plan"
        trip_id = conn.execute(
            "INSERT INTO trips(user_id,title,city,trip_date,group_name,stops,created_at) "
            "VALUES(?,?,?,?,?,?,?)",
            (user["id"], title, places[0]["city"], body.trip_date.isoformat(),
             body.group_name, json.dumps(stops), iso())).lastrowid
        audit(conn, user["id"], "trip_auto_built", str(trip_id))
        return fetch(conn, trip_id)


@router.get("/{trip_id}")
def get_trip(trip_id: int, user=Depends(current_user), conn=Depends(read_db)):
    return trip_out(owned(conn, trip_id, user["id"]))


@router.put("/{trip_id}")
def update(trip_id: int, body: TripUpdate, user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        row = owned(conn, trip_id, user["id"])
        save_stops(conn, row, body.version, dump(body.stops), "Edited by you")
        conn.execute("UPDATE trips SET title=?, city=?, trip_date=?, group_name=? WHERE id=?",
                     (body.title, body.city, body.trip_date.isoformat(), body.group_name, trip_id))
        audit(conn, user["id"], "trip_updated", str(trip_id))
        return fetch(conn, trip_id)


@router.delete("/{trip_id}", status_code=204)
def soft_delete(trip_id: int, user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        owned(conn, trip_id, user["id"])
        conn.execute("UPDATE trips SET deleted_at=? WHERE id=?", (iso(), trip_id))
        audit(conn, user["id"], "trip_moved_to_bin", str(trip_id))


@router.post("/{trip_id}/restore")
def restore(trip_id: int, user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        owned(conn, trip_id, user["id"], deleted=True)
        conn.execute("UPDATE trips SET deleted_at=NULL WHERE id=?", (trip_id,))
        audit(conn, user["id"], "trip_restored", str(trip_id))
        return fetch(conn, trip_id)


@router.post("/{trip_id}/replan")
def propose(trip_id: int, body: Disruption, user=Depends(current_user), conn=Depends(read_db)):
    trip = trip_out(owned(conn, trip_id, user["id"]))
    alternatives = [dict(r) for r in conn.execute(
        "SELECT * FROM places WHERE lower(city)=lower(?) AND deleted_at IS NULL "
        "ORDER BY popularity DESC, name", (trip["city"],))]
    try:
        result = services.replan(trip["stops"], body.kind, body.stop_index,
                                 body.delay_min, alternatives)
    except ValueError as error:
        raise HTTPException(400, str(error)) from None
    return {**result, "version": trip["version"]}


@router.post("/{trip_id}/apply")
def apply_plan(trip_id: int, body: ApplyPlan, user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        row = owned(conn, trip_id, user["id"])
        save_stops(conn, row, body.version, dump(body.stops), body.reason)
        audit(conn, user["id"], "trip_replanned", str(trip_id))
        return fetch(conn, trip_id)


@router.post("/{trip_id}/undo")
def undo(trip_id: int, user=Depends(current_user), tx=Depends(write_db)):
    """Restore the previous plan. History is kept: the current plan is saved too."""
    with tx() as conn:
        row = owned(conn, trip_id, user["id"])
        previous = conn.execute(
            "SELECT * FROM trip_revisions WHERE trip_id=? ORDER BY id DESC LIMIT 1",
            (trip_id,)).fetchone()
        if previous is None:
            raise HTTPException(400, "Nothing to undo")
        save_stops(conn, row, row["version"], previous["stops"], "Undo")
        audit(conn, user["id"], "trip_undo", str(trip_id))
        return fetch(conn, trip_id)


@router.get("/{trip_id}/weather")
def trip_weather(trip_id: int, request: Request, user=Depends(current_user),
                 conn=Depends(read_db)):
    trip = owned(conn, trip_id, user["id"])
    place = conn.execute(
        "SELECT latitude,longitude FROM places WHERE lower(city)=lower(?) "
        "AND latitude IS NOT NULL AND deleted_at IS NULL LIMIT 1", (trip["city"],)).fetchone()
    chance = None
    if place and request.app.state.settings.weather_enabled:
        chance = weather.rain_forecast(place["latitude"], place["longitude"], trip["trip_date"])
    return {"available": chance is not None, "rain_chance": chance,
            "rain_likely": chance is not None and chance >= 60}


@router.get("/{trip_id}/expenses")
def list_expenses(trip_id: int, user=Depends(current_user), conn=Depends(read_db)):
    owned(conn, trip_id, user["id"])
    rows = conn.execute(
        "SELECT id,title,category,amount,created_at FROM trip_expenses WHERE trip_id=? ORDER BY id DESC",
        (trip_id,))
    return [dict(r) for r in rows]


@router.post("/{trip_id}/expenses", status_code=201)
def add_expense(trip_id: int, body: ExpenseIn, user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        owned(conn, trip_id, user["id"])
        exp_id = conn.execute(
            "INSERT INTO trip_expenses(trip_id,title,category,amount,created_at) VALUES(?,?,?,?,?)",
            (trip_id, body.title, body.category, body.amount, iso())).lastrowid
        row = conn.execute(
            "SELECT id,title,category,amount,created_at FROM trip_expenses WHERE id=?",
            (exp_id,)).fetchone()
        return dict(row)


@router.delete("/{trip_id}/expenses/{expense_id}", status_code=204)
def delete_expense(trip_id: int, expense_id: int, user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        owned(conn, trip_id, user["id"])
        changed = conn.execute(
            "DELETE FROM trip_expenses WHERE id=? AND trip_id=?",
            (expense_id, trip_id)).rowcount
        if not changed:
            raise HTTPException(404, "Expense not found")


@router.get("/{trip_id}/checklist")
def list_checklist(trip_id: int, rain_likely: bool = False,
                   user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        owned(conn, trip_id, user["id"])
        rows = [dict(r) for r in conn.execute(
            "SELECT id,item,done FROM trip_checklist WHERE trip_id=? ORDER BY id",
            (trip_id,))]
        if not rows:
            defaults = ["Photo ID / Tickets", "Phone & Power bank",
                        "Water bottle", "Small cash (₹100/₹50 notes)"]
            if rain_likely:
                defaults.insert(0, "Umbrella / Raincoat (rain likely)")
            for item in defaults:
                conn.execute(
                    "INSERT INTO trip_checklist(trip_id,item,done,created_at) VALUES(?,?,0,?)",
                    (trip_id, item, iso()))
            rows = [dict(r) for r in conn.execute(
                "SELECT id,item,done FROM trip_checklist WHERE trip_id=? ORDER BY id",
                (trip_id,))]
        return rows


@router.post("/{trip_id}/checklist", status_code=201)
def add_checklist(trip_id: int, body: ChecklistIn,
                  user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        owned(conn, trip_id, user["id"])
        item_id = conn.execute(
            "INSERT INTO trip_checklist(trip_id,item,done,created_at) VALUES(?,?,0,?)",
            (trip_id, body.item, iso())).lastrowid
        row = conn.execute("SELECT id,item,done FROM trip_checklist WHERE id=?",
                           (item_id,)).fetchone()
        return dict(row)


@router.post("/{trip_id}/checklist/{item_id}/toggle")
def toggle_checklist(trip_id: int, item_id: int,
                     user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        owned(conn, trip_id, user["id"])
        row = conn.execute("SELECT id,item,done FROM trip_checklist WHERE id=? AND trip_id=?",
                           (item_id, trip_id)).fetchone()
        if row is None:
            raise HTTPException(404, "Checklist item not found")
        new_done = 0 if row["done"] else 1
        conn.execute("UPDATE trip_checklist SET done=? WHERE id=?", (new_done, item_id))
        return {"id": row["id"], "item": row["item"], "done": new_done}


@router.delete("/{trip_id}/checklist/{item_id}", status_code=204)
def delete_checklist(trip_id: int, item_id: int,
                     user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        owned(conn, trip_id, user["id"])
        changed = conn.execute(
            "DELETE FROM trip_checklist WHERE id=? AND trip_id=?",
            (item_id, trip_id)).rowcount
        if not changed:
            raise HTTPException(404, "Checklist item not found")
