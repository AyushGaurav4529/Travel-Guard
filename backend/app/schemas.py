import re
from datetime import date

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

CATEGORIES = ("history", "culture", "nature", "food", "shopping", "adventure", "spiritual")
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


def clean_email(value: str) -> str:
    value = value.strip().lower()
    if len(value) > 254 or not EMAIL_RE.match(value):
        raise ValueError("Enter a valid email address")
    return value


class Credentials(BaseModel):
    # Passwords are not whitespace-stripped.
    model_config = ConfigDict(extra="forbid")
    email: str
    password: str = Field(min_length=1, max_length=128)
    _email = field_validator("email")(clean_email)


class Register(Credentials):
    name: str = Field(min_length=1, max_length=60)
    password: str = Field(min_length=10, max_length=128)


class ResetPassword(BaseModel):
    model_config = ConfigDict(extra="forbid")
    email: str
    recovery_code: str = Field(max_length=40)
    new_password: str = Field(min_length=10, max_length=128)
    _email = field_validator("email")(clean_email)


class Refresh(Strict):
    refresh_token: str = Field(max_length=200)


class PasswordOnly(BaseModel):
    model_config = ConfigDict(extra="forbid")
    password: str = Field(max_length=128)


class Stop(Strict):
    name: str = Field(min_length=1, max_length=80)
    start_min: int = Field(ge=0, le=1439)
    duration_min: int = Field(ge=5, le=1440)
    indoor: bool = False
    fixed: bool = False
    notes: str = Field(default="", max_length=200)

    @model_validator(mode="after")
    def same_day(self):
        if self.start_min + self.duration_min > 1440:
            raise ValueError("A stop must end by midnight")
        return self


class TripIn(Strict):
    title: str = Field(min_length=1, max_length=80)
    city: str = Field(min_length=1, max_length=60)
    trip_date: date
    group_name: str = Field(default="", max_length=60)
    stops: list[Stop] = Field(default_factory=list, max_length=30)


class TripUpdate(TripIn):
    version: int = Field(ge=1)


class Disruption(Strict):
    kind: str = Field(pattern="^(delay|closure|weather)$")
    stop_index: int = Field(ge=0, le=29)
    delay_min: int = Field(default=0, ge=0, le=720)

    @model_validator(mode="after")
    def delay_needed(self):
        if self.kind == "delay" and self.delay_min <= 0:
            raise ValueError("Enter how many minutes you are delayed")
        return self


class ApplyPlan(Strict):
    version: int = Field(ge=1)
    stops: list[Stop] = Field(max_length=30)
    reason: str = Field(min_length=1, max_length=200)


class QuoteCheck(Strict):
    price_id: int
    quoted: int = Field(gt=0, le=10_000_000)
    quantity: float = Field(default=1, gt=0, le=1000)


class CrowdReport(Strict):
    level: int = Field(ge=1, le=5)


class ExpenseIn(Strict):
    title: str = Field(min_length=1, max_length=80)
    category: str = Field(default="other", min_length=1, max_length=30)
    amount: int = Field(gt=0, le=10_000_000)


class ChecklistIn(Strict):
    item: str = Field(min_length=1, max_length=80)


class PriceReportIn(Strict):
    paid: int = Field(gt=0, le=10_000_000)


class AutoBuildIn(Strict):
    city: str = Field(min_length=1, max_length=60)
    trip_date: date
    title: str = Field(default="", max_length=80)
    group_name: str = Field(default="", max_length=60)
    start_min: int = Field(default=540, ge=0, le=1380)
    end_min: int = Field(default=1140, ge=60, le=1440)
    budget: int = Field(default=1500, ge=0, le=10_000_000)
    interests: list[str] = Field(default_factory=list, max_length=10)
    rain: bool = False

    @model_validator(mode="after")
    def window(self):
        if self.end_min <= self.start_min + 30:
            raise ValueError("End time must be at least 30 minutes after start time")
        return self


class PlaceIn(Strict):
    city: str = Field(min_length=1, max_length=60)
    name: str = Field(min_length=1, max_length=80)
    category: str
    cost: int = Field(ge=0, le=1_000_000)
    minutes: int = Field(ge=5, le=1440)
    indoor: bool
    open_min: int = Field(ge=0, le=1439)
    close_min: int = Field(ge=1, le=1440)
    popularity: int = Field(ge=1, le=5)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)

    @field_validator("category")
    @classmethod
    def known(cls, value):
        if value not in CATEGORIES:
            raise ValueError(f"Category must be one of {', '.join(CATEGORIES)}")
        return value

    @model_validator(mode="after")
    def hours(self):
        if self.close_min <= self.open_min:
            raise ValueError("Closing time must be after opening time")
        return self


class PriceIn(Strict):
    city: str = Field(min_length=1, max_length=60)
    service: str = Field(min_length=1, max_length=80)
    unit: str = Field(min_length=1, max_length=30)
    low: int = Field(gt=0, le=10_000_000)
    high: int = Field(gt=0, le=10_000_000)

    @model_validator(mode="after")
    def order(self):
        if self.high < self.low:
            raise ValueError("High price must not be below low price")
        return self


class ActiveFlag(Strict):
    active: bool
