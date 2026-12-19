"""Optional live weather from Open-Meteo. Their free tier is for non-commercial
use; check their terms before a commercial launch."""
import httpx


def rain_forecast(latitude: float, longitude: float, day: str) -> int | None:
    """Maximum rain probability (%) for the date, or None if unavailable."""
    try:
        response = httpx.get("https://api.open-meteo.com/v1/forecast", timeout=6, params={
            "latitude": latitude, "longitude": longitude, "timezone": "auto",
            "daily": "precipitation_probability_max", "start_date": day, "end_date": day})
        response.raise_for_status()
        value = response.json()["daily"]["precipitation_probability_max"][0]
        return None if value is None else int(value)
    except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError):
        return None
