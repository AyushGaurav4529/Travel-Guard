"""Operator commands: seed, make-admin, backup, check.

    python -m app.manage seed
    python -m app.manage make-admin you@example.com
    python -m app.manage backup backups/
    python -m app.manage check
"""
import os
import sqlite3
import sys

from .config import Settings
from .db import audit, connect, init_db, now, transaction
from .seed import seed


def backup(db_path: str, folder: str) -> str:
    """Consistent online copy. Existing backups are never overwritten or removed."""
    os.makedirs(folder, exist_ok=True)
    target = os.path.join(folder, f"travelguard-{now():%Y%m%d-%H%M%S-%f}.db")
    source, copy = connect(db_path), sqlite3.connect(target)
    try:
        source.backup(copy)
        if copy.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
            raise RuntimeError("Backup failed the integrity check")
    finally:
        copy.close()
        source.close()
    os.chmod(target, 0o600)
    return target


def main(argv: list[str]) -> int:
    path = Settings().db_path
    init_db(path)
    command = argv[0] if argv else ""
    if command == "seed":
        print(f"Added {seed(path)} sample records")
    elif command == "make-admin" and len(argv) == 2:
        with transaction(path) as conn:
            changed = conn.execute("UPDATE users SET role='admin' WHERE email=?",
                                   (argv[1].lower(),)).rowcount
            if changed:
                audit(conn, None, "made_admin", argv[1].lower())
        print("Done" if changed else "No such user. Register in the app first.")
        return 0 if changed else 1
    elif command == "backup" and len(argv) == 2:
        print(backup(path, argv[1]))
    elif command == "check":
        conn = connect(path)
        try:
            result = conn.execute("PRAGMA integrity_check").fetchone()[0]
        finally:
            conn.close()
        print(result)
        return 0 if result == "ok" else 1
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
