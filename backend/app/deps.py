from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .db import connect, iso, transaction
from .security import token_hash

bearer = HTTPBearer(auto_error=False)


def db_path(request: Request) -> str:
    return request.app.state.settings.db_path


def read_db(request: Request):
    conn = connect(db_path(request))
    try:
        yield conn
    finally:
        conn.close()


def write_db(request: Request):
    return lambda: transaction(db_path(request))


def current_user(request: Request,
                 creds: HTTPAuthorizationCredentials | None = Depends(bearer)) -> dict:
    if creds is None:
        raise HTTPException(401, "Please sign in")
    conn = connect(db_path(request))
    try:
        row = conn.execute(
            "SELECT u.id,u.email,u.name,u.role,s.id AS session_id FROM sessions s "
            "JOIN users u ON u.id=s.user_id "
            "WHERE s.access_hash=? AND s.access_expires>? AND u.active=1",
            (token_hash(creds.credentials), iso())).fetchone()
    finally:
        conn.close()
    if row is None:
        raise HTTPException(401, "Session expired, please sign in again")
    return dict(row)


def admin_user(user: dict = Depends(current_user)) -> dict:
    if user["role"] != "admin":
        raise HTTPException(403, "Admin access required")
    return user
