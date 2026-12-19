import hashlib
import secrets
import threading
import time
from collections import defaultdict, deque

from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError

_hasher = PasswordHasher()
# Verified against when an account does not exist, so timing does not reveal it.
_DUMMY = _hasher.hash(secrets.token_urlsafe(16))


def hash_secret(value: str) -> str:
    return _hasher.hash(value)


def verify_secret(hashed: str | None, value: str) -> bool:
    try:
        ok = _hasher.verify(hashed or _DUMMY, value)
    except (VerificationError, InvalidHashError):
        return False
    return ok and hashed is not None


def new_token() -> str:
    return secrets.token_urlsafe(32)


def token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def new_recovery_code() -> str:
    raw = secrets.token_hex(10).upper()
    return "-".join(raw[i:i + 4] for i in range(0, 20, 4))


class RateLimiter:
    """Sliding one-minute window, in memory (correct for a single process)."""

    def __init__(self) -> None:
        self._hits: dict[str, deque] = defaultdict(deque)
        self._lock = threading.Lock()

    def allow(self, key: str, limit: int) -> bool:
        moment = time.monotonic()
        with self._lock:
            if len(self._hits) > 10000:
                for k in [k for k, v in self._hits.items() if not v or moment - v[-1] > 60]:
                    del self._hits[k]
            hits = self._hits[key]
            while hits and moment - hits[0] > 60:
                hits.popleft()
            if len(hits) >= limit:
                return False
            hits.append(moment)
            return True
