"""SQLite storage.

Data safety: user data is never hard-deleted by normal requests. Rows get a
`deleted_at` timestamp and can be restored. Database triggers block DELETE on
protected tables unless an explicit, audited erase operation unlocks it.
"""
import json
import os
import sqlite3
from contextlib import contextmanager
from datetime import datetime, timezone

SCHEMA = """
CREATE TABLE IF NOT EXISTS users(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  email TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  recovery_hash TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'user' CHECK(role IN ('user','admin')),
  active INTEGER NOT NULL DEFAULT 1,
  failed_logins INTEGER NOT NULL DEFAULT 0,
  locked_until TEXT,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL REFERENCES users(id),
  access_hash TEXT NOT NULL UNIQUE,
  refresh_hash TEXT NOT NULL UNIQUE,
  access_expires TEXT NOT NULL,
  refresh_expires TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS trips(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL REFERENCES users(id),
  title TEXT NOT NULL,
  city TEXT NOT NULL,
  trip_date TEXT NOT NULL,
  group_name TEXT NOT NULL DEFAULT '',
  stops TEXT NOT NULL DEFAULT '[]',
  version INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  deleted_at TEXT
);
CREATE TABLE IF NOT EXISTS trip_revisions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  trip_id INTEGER NOT NULL REFERENCES trips(id),
  version INTEGER NOT NULL,
  stops TEXT NOT NULL,
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS trip_expenses(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  trip_id INTEGER NOT NULL REFERENCES trips(id),
  title TEXT NOT NULL,
  category TEXT NOT NULL,
  amount INTEGER NOT NULL,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS trip_checklist(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  trip_id INTEGER NOT NULL REFERENCES trips(id),
  item TEXT NOT NULL,
  done INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS price_reports(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  price_id INTEGER NOT NULL REFERENCES prices(id),
  user_id INTEGER REFERENCES users(id),
  paid INTEGER NOT NULL,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS places(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  city TEXT NOT NULL,
  name TEXT NOT NULL,
  category TEXT NOT NULL,
  cost INTEGER NOT NULL,
  minutes INTEGER NOT NULL,
  indoor INTEGER NOT NULL,
  open_min INTEGER NOT NULL,
  close_min INTEGER NOT NULL,
  popularity INTEGER NOT NULL,
  latitude REAL,
  longitude REAL,
  is_sample INTEGER NOT NULL DEFAULT 0,
  deleted_at TEXT
);
CREATE TABLE IF NOT EXISTS prices(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  city TEXT NOT NULL,
  service TEXT NOT NULL,
  unit TEXT NOT NULL,
  low INTEGER NOT NULL,
  high INTEGER NOT NULL,
  is_sample INTEGER NOT NULL DEFAULT 0,
  deleted_at TEXT
);
CREATE TABLE IF NOT EXISTS crowd_reports(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  place_id INTEGER NOT NULL REFERENCES places(id),
  user_id INTEGER REFERENCES users(id),
  level INTEGER NOT NULL CHECK(level BETWEEN 1 AND 5),
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS audit_log(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER,
  action TEXT NOT NULL,
  detail TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS erase_unlock(flag INTEGER);
CREATE INDEX IF NOT EXISTS idx_trips_user ON trips(user_id);
CREATE INDEX IF NOT EXISTS idx_places_city ON places(city);
CREATE INDEX IF NOT EXISTS idx_crowd_place ON crowd_reports(place_id);
"""

PROTECTED = ("users", "trips", "trip_revisions", "places", "prices", "audit_log")


def now() -> datetime:
    return datetime.now(timezone.utc)


def iso(value: datetime | None = None) -> str:
    return (value or now()).isoformat(timespec="seconds")


def connect(path: str) -> sqlite3.Connection:
    conn = sqlite3.connect(path, timeout=15, isolation_level=None,
                           check_same_thread=False)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys=ON")
    conn.execute("PRAGMA busy_timeout=15000")
    return conn


@contextmanager
def transaction(path: str):
    """One write-locked transaction: commits on success, rolls back on error."""
    conn = connect(path)
    try:
        conn.execute("BEGIN IMMEDIATE")
        yield conn
        conn.execute("COMMIT")
    except BaseException:
        if conn.in_transaction:
            conn.execute("ROLLBACK")
        raise
    finally:
        conn.close()


def init_db(path: str) -> None:
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    conn = connect(path)
    try:
        conn.execute("PRAGMA journal_mode=WAL")
        conn.executescript(SCHEMA)
        cols = {r[1] for r in conn.execute("PRAGMA table_info(trips)")}
        if "group_name" not in cols:
            conn.execute("ALTER TABLE trips ADD COLUMN group_name TEXT NOT NULL DEFAULT ''")
        for table in PROTECTED:
            # `table` comes from the constant tuple above, never from input.
            conn.execute(
                f"CREATE TRIGGER IF NOT EXISTS protect_{table} BEFORE DELETE ON {table} "
                "WHEN NOT EXISTS (SELECT 1 FROM erase_unlock) "
                "BEGIN SELECT RAISE(ABORT, 'protected: deletion not permitted'); END")
    finally:
        conn.close()


def audit(conn: sqlite3.Connection, user_id: int | None, action: str, detail: str = "") -> None:
    conn.execute("INSERT INTO audit_log(user_id,action,detail,created_at) VALUES(?,?,?,?)",
                 (user_id, action, detail, iso()))


def trip_out(row: sqlite3.Row) -> dict:
    return {"id": row["id"], "title": row["title"], "city": row["city"],
            "trip_date": row["trip_date"], "group_name": row["group_name"],
            "stops": json.loads(row["stops"]), "version": row["version"]}
