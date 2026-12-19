"""Admin endpoints. Deletion is always reversible here."""
from fastapi import APIRouter, Depends, HTTPException

from ..db import audit, iso
from ..deps import admin_user, read_db, write_db
from ..schemas import ActiveFlag, PlaceIn, PriceIn

router = APIRouter(prefix="/admin", tags=["admin"])


def _insert(conn, table: str, data: dict) -> int:
    # Table and column names come from our schemas, never from request keys
    # (schemas forbid unknown fields).
    columns = ",".join(data)
    marks = ",".join("?" * len(data))
    return conn.execute(f"INSERT INTO {table}({columns}) VALUES({marks})",
                        tuple(data.values())).lastrowid


@router.post("/places", status_code=201)
def add_place(body: PlaceIn, admin=Depends(admin_user), tx=Depends(write_db)):
    with tx() as conn:
        new_id = _insert(conn, "places", body.model_dump())
        audit(conn, admin["id"], "place_added", str(new_id))
    return {"id": new_id}


@router.post("/prices", status_code=201)
def add_price(body: PriceIn, admin=Depends(admin_user), tx=Depends(write_db)):
    with tx() as conn:
        new_id = _insert(conn, "prices", body.model_dump())
        audit(conn, admin["id"], "price_added", str(new_id))
    return {"id": new_id}


def _set_deleted(tx, admin, table: str, item_id: int, value: str | None):
    with tx() as conn:
        changed = conn.execute(f"UPDATE {table} SET deleted_at=? WHERE id=?",
                               (value, item_id)).rowcount
        if not changed:
            raise HTTPException(404, "Not found")
        audit(conn, admin["id"], f"{table}_{'hidden' if value else 'restored'}", str(item_id))


@router.delete("/places/{item_id}", status_code=204)
def hide_place(item_id: int, admin=Depends(admin_user), tx=Depends(write_db)):
    _set_deleted(tx, admin, "places", item_id, iso())


@router.post("/places/{item_id}/restore", status_code=204)
def restore_place(item_id: int, admin=Depends(admin_user), tx=Depends(write_db)):
    _set_deleted(tx, admin, "places", item_id, None)


@router.delete("/prices/{item_id}", status_code=204)
def hide_price(item_id: int, admin=Depends(admin_user), tx=Depends(write_db)):
    _set_deleted(tx, admin, "prices", item_id, iso())


@router.post("/prices/{item_id}/restore", status_code=204)
def restore_price(item_id: int, admin=Depends(admin_user), tx=Depends(write_db)):
    _set_deleted(tx, admin, "prices", item_id, None)


@router.get("/users")
def users(admin=Depends(admin_user), conn=Depends(read_db)):
    return [dict(r) for r in conn.execute(
        "SELECT id,email,name,role,active,created_at FROM users ORDER BY id DESC LIMIT 200")]


@router.post("/users/{user_id}/active", status_code=204)
def set_active(user_id: int, body: ActiveFlag, admin=Depends(admin_user), tx=Depends(write_db)):
    if user_id == admin["id"]:
        raise HTTPException(400, "You cannot disable your own account")
    with tx() as conn:
        if not conn.execute("UPDATE users SET active=? WHERE id=?",
                            (int(body.active), user_id)).rowcount:
            raise HTTPException(404, "Not found")
        if not body.active:
            conn.execute("DELETE FROM sessions WHERE user_id=?", (user_id,))
        audit(conn, admin["id"], "user_enabled" if body.active else "user_disabled", str(user_id))


@router.get("/audit")
def audit_log(admin=Depends(admin_user), conn=Depends(read_db)):
    return [dict(r) for r in conn.execute("SELECT * FROM audit_log ORDER BY id DESC LIMIT 200")]
