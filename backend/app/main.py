import logging

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import HTMLResponse, JSONResponse

from .config import Settings
from .db import init_db
from .routers import admin, auth, explore, trips
from .security import RateLimiter

log = logging.getLogger("travelguard")
MAX_BODY = 64 * 1024


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings()
    init_db(settings.db_path)
    app = FastAPI(title="TravelGuard AI API", version="1.0.0",
                  docs_url="/docs" if settings.docs_enabled else None,
                  redoc_url=None,
                  openapi_url="/openapi.json" if settings.docs_enabled else None)
    app.state.settings = settings
    limiter = RateLimiter()

    @app.middleware("http")
    async def guard(request: Request, call_next):
        client = request.client.host if request.client else "unknown"
        is_auth = request.url.path.startswith("/auth/") and request.method == "POST"
        limit = settings.auth_rate_per_minute if is_auth else settings.rate_per_minute
        if not limiter.allow(f"{client}:{'auth' if is_auth else 'api'}", limit):
            return JSONResponse({"detail": "Too many requests. Please wait a minute."}, 429)
        if request.method in ("POST", "PUT", "PATCH"):
            length = request.headers.get("content-length")
            if length is not None and (not length.isdigit() or int(length) > MAX_BODY):
                return JSONResponse({"detail": "Request too large"}, 413)
            if len(await request.body()) > MAX_BODY:
                return JSONResponse({"detail": "Request too large"}, 413)
        try:
            response = await call_next(request)
        except Exception:
            log.exception("Unhandled error on %s %s", request.method, request.url.path)
            response = JSONResponse({"detail": "Something went wrong. Please try again."}, 500)
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["Cache-Control"] = "no-store"
        return response

    @app.exception_handler(RequestValidationError)
    async def invalid(_: Request, error: RequestValidationError):
        # Never echo submitted values (they may contain passwords).
        first = error.errors()[0]
        field = str(first["loc"][-1])
        message = first["msg"].removeprefix("Value error, ")
        return JSONResponse({"detail": f"{field}: {message}"}, 422)

    @app.get("/health")
    def health():
        return {"status": "ok"}

    @app.get("/privacy", response_class=HTMLResponse)
    def privacy():
        return ("<!doctype html><meta charset=utf-8><title>TravelGuard AI privacy</title>"
                "<h1>Privacy policy (draft: complete before launch)</h1>"
                "<p>We store your name, email, hashed password, trips and crowd reports. "
                "We do not collect GPS location. You can export your data or permanently "
                "delete your account in the app. Backups expire after [RETENTION PERIOD]."
                "</p><p>Operator and contact: [YOUR NAME AND EMAIL]</p>")

    for module in (auth, trips, explore, admin):
        app.include_router(module.router)
    return app
