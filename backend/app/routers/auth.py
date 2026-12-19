import sqlite3
from datetime import timedelta

from fastapi import APIRouter, Depends, HTTPException, Request

from ..db import audit, iso, now
from ..deps import current_user, read_db, write_db
from ..schemas import Credentials, PasswordOnly, Refresh, Register, ResetPassword
from ..security import (hash_secret, new_recovery_code, new_token, token_hash,
                        verify_secret)

router = APIRouter(prefix="/auth", tags=["auth"])
MAX_FAILURES = 5
LOCK_MINUTES = 15


def _new_session(conn, request: Request, user_id: int) -> dict:
    settings = request.app.state.settings
    access, refresh = new_token(), new_token()
    conn.execute("DELETE FROM sessions WHERE user_id=? AND refresh_expires<?", (user_id, iso()))
    conn.execute(
        "INSERT INTO sessions(user_id,access_hash,refresh_hash,access_expires,refresh_expires) "
        "VALUES(?,?,?,?,?)",
        (user_id, token_hash(access), token_hash(refresh),
         iso(now() + timedelta(minutes=settings.access_minutes)),
         iso(now() + timedelta(days=settings.refresh_days))))
    return {"access_token": access, "refresh_token": refresh}


@router.post("/register", status_code=201)
def register(body: Register, request: Request, tx=Depends(write_db)):
    code = new_recovery_code()
    password_hash, recovery_hash = hash_secret(body.password), hash_secret(code)
    try:
        with tx() as conn:
            user_id = conn.execute(
                "INSERT INTO users(email,name,password_hash,recovery_hash,created_at) "
                "VALUES(?,?,?,?,?)",
                (body.email, body.name.strip() or "Traveller", password_hash,
                 recovery_hash, iso())).lastrowid
            audit(conn, user_id, "register")
            tokens = _new_session(conn, request, user_id)
    except sqlite3.IntegrityError:
        raise HTTPException(409, "An account with this email already exists") from None
    return {**tokens, "recovery_code": code}


@router.post("/login")
def login(body: Credentials, request: Request, tx=Depends(write_db)):
    failure = None
    with tx() as conn:
        user = conn.execute("SELECT * FROM users WHERE email=?", (body.email,)).fetchone()
        locked = bool(user and user["locked_until"] and user["locked_until"] > iso())
        valid = verify_secret(user["password_hash"] if user else None, body.password)
        if locked:
            failure = (429, "Too many attempts. Try again in 15 minutes.")
        elif not valid or not user["active"]:
            if user:
                count = user["failed_logins"] + 1
                until = (iso(now() + timedelta(minutes=LOCK_MINUTES))
                         if count >= MAX_FAILURES else None)
                conn.execute("UPDATE users SET failed_logins=?, locked_until=? WHERE id=?",
                             (0 if until else count, until, user["id"]))
                audit(conn, user["id"], "login_failed")
            failure = (401, "Wrong email or password")
        else:
            conn.execute("UPDATE users SET failed_logins=0, locked_until=NULL WHERE id=?",
                         (user["id"],))
            audit(conn, user["id"], "login")
            tokens = _new_session(conn, request, user["id"])
    if failure:  # raised after commit so the failure counter is kept
        raise HTTPException(*failure)
    return tokens


@router.post("/refresh")
def refresh(body: Refresh, request: Request, tx=Depends(write_db)):
    with tx() as conn:
        row = conn.execute(
            "SELECT s.id,s.user_id FROM sessions s JOIN users u ON u.id=s.user_id "
            "WHERE s.refresh_hash=? AND s.refresh_expires>? AND u.active=1",
            (token_hash(body.refresh_token), iso())).fetchone()
        if row is None:
            raise HTTPException(401, "Please sign in again")
        conn.execute("DELETE FROM sessions WHERE id=?", (row["id"],))  # rotate
        return _new_session(conn, request, row["user_id"])


@router.post("/reset-password")
def reset_password(body: ResetPassword, tx=Depends(write_db)):
    new_code = new_recovery_code()
    with tx() as conn:
        user = conn.execute("SELECT * FROM users WHERE email=? AND active=1",
                            (body.email,)).fetchone()
        if not verify_secret(user["recovery_hash"] if user else None,
                             body.recovery_code.strip().upper()):
            raise HTTPException(401, "Email or recovery code is incorrect")
        conn.execute("UPDATE users SET password_hash=?, recovery_hash=?, failed_logins=0, "
                     "locked_until=NULL WHERE id=?",
                     (hash_secret(body.new_password), hash_secret(new_code), user["id"]))
        conn.execute("DELETE FROM sessions WHERE user_id=?", (user["id"],))
        audit(conn, user["id"], "password_reset")
    return {"recovery_code": new_code}


@router.post("/logout", status_code=204)
def logout(user=Depends(current_user), tx=Depends(write_db)):
    with tx() as conn:
        conn.execute("DELETE FROM sessions WHERE id=?", (user["session_id"],))


@router.get("/me")
def me(user=Depends(current_user)):
    return {k: user[k] for k in ("id", "email", "name", "role")}


@router.get("/export")
def export(user=Depends(current_user), conn=Depends(read_db)):
    """Everything personal that is stored about the signed-in user."""
    uid = user["id"]

    def rows(sql):
        return [dict(r) for r in conn.execute(sql, (uid,))]

    return {
        "account": rows("SELECT email,name,created_at FROM users WHERE id=?"),
        "trips": rows("SELECT * FROM trips WHERE user_id=?"),
        "trip_history": rows("SELECT r.* FROM trip_revisions r JOIN trips t ON t.id=r.trip_id "
                             "WHERE t.user_id=?"),
        "trip_expenses": rows("SELECT e.* FROM trip_expenses e JOIN trips t ON t.id=e.trip_id "
                              "WHERE t.user_id=?"),
        "trip_checklist": rows("SELECT c.* FROM trip_checklist c JOIN trips t ON t.id=c.trip_id "
                               "WHERE t.user_id=?"),
        "price_reports": rows("SELECT price_id,paid,created_at FROM price_reports "
                              "WHERE user_id=?"),
        "crowd_reports": rows("SELECT place_id,level,created_at FROM crowd_reports "
                              "WHERE user_id=?"),
    }


@router.post("/delete-account", status_code=204)
def delete_account(body: PasswordOnly, user=Depends(current_user), tx=Depends(write_db)):
    """Permanent erasure, only on the user's own password-confirmed request."""
    with tx() as conn:
        uid = user["id"]
        row = conn.execute("SELECT password_hash,role FROM users WHERE id=?", (uid,)).fetchone()
        if not verify_secret(row["password_hash"], body.password):
            raise HTTPException(403, "Password is incorrect")
        if row["role"] == "admin":
            raise HTTPException(400, "Admin accounts cannot be deleted from the app")
        conn.execute("INSERT INTO erase_unlock(flag) VALUES(1)")
        conn.execute("DELETE FROM trip_checklist WHERE trip_id IN "
                     "(SELECT id FROM trips WHERE user_id=?)", (uid,))
        conn.execute("DELETE FROM trip_expenses WHERE trip_id IN "
                     "(SELECT id FROM trips WHERE user_id=?)", (uid,))
        conn.execute("DELETE FROM trip_revisions WHERE trip_id IN "
                     "(SELECT id FROM trips WHERE user_id=?)", (uid,))
        conn.execute("DELETE FROM trips WHERE user_id=?", (uid,))
        conn.execute("UPDATE price_reports SET user_id=NULL WHERE user_id=?", (uid,))
        conn.execute("UPDATE crowd_reports SET user_id=NULL WHERE user_id=?", (uid,))
        conn.execute("DELETE FROM sessions WHERE user_id=?", (uid,))
        conn.execute("DELETE FROM users WHERE id=?", (uid,))
        conn.execute("DELETE FROM erase_unlock")
        audit(conn, uid, "account_erased_by_owner")
