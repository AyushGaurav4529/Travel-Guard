"""Settings, all overridable by environment variables."""
import os


class Settings:
    def __init__(self) -> None:
        self.db_path = os.getenv("TG_DB_PATH", "data/travelguard.db")
        self.access_minutes = int(os.getenv("TG_ACCESS_MINUTES", "30"))
        self.refresh_days = int(os.getenv("TG_REFRESH_DAYS", "30"))
        self.rate_per_minute = int(os.getenv("TG_RATE_PER_MINUTE", "120"))
        self.auth_rate_per_minute = int(os.getenv("TG_AUTH_RATE_PER_MINUTE", "10"))
        self.weather_enabled = os.getenv("TG_WEATHER", "1") == "1"
        self.docs_enabled = os.getenv("TG_DOCS", "0") == "1"
