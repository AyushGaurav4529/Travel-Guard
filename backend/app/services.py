"""Pure decision logic for the four modules. Rule-based and explainable."""

DAY_END = 1440


def hhmm(minutes: int) -> str:
    return f"{minutes // 60:02d}:{minutes % 60:02d}"


# ---------- TripShield ----------
def replan(stops: list[dict], kind: str, index: int, delay_min: int,
           alternatives: list[dict]) -> dict:
    """Propose a new plan. Never mutates the input and never saves anything."""
    plan = [dict(s) for s in sorted(stops, key=lambda s: s["start_min"])]
    if not 0 <= index < len(plan):
        raise ValueError("That stop does not exist")
    changes: list[str] = []
    warnings: list[str] = []
    used = {s["name"].lower() for s in plan}

    def substitute(i: int, indoor_only: bool) -> bool:
        stop = plan[i]
        start, end = stop["start_min"], stop["start_min"] + stop["duration_min"]
        for place in alternatives:
            length = min(place["minutes"], stop["duration_min"])
            if (place["name"].lower() in used or (indoor_only and not place["indoor"])
                    or place["open_min"] > start or place["close_min"] < start + length
                    or start + length > end):
                continue
            changes.append(f"Replaced {stop['name']} with {place['name']} at {hhmm(start)}")
            used.add(place["name"].lower())
            plan[i] = {"name": place["name"], "start_min": start, "duration_min": length,
                       "indoor": bool(place["indoor"]), "fixed": False}
            return True
        return False

    if kind == "delay":
        cursor = plan[index]["start_min"] + delay_min
        kept = plan[:index]
        for i in range(index, len(plan)):
            stop = plan[i]
            if stop["fixed"]:
                if i == index or cursor > stop["start_min"]:
                    warnings.append(f"{stop['name']} is a fixed booking at "
                                    f"{hhmm(stop['start_min'])} and may be missed. "
                                    "Contact the provider.")
                kept.append(stop)
                cursor = max(cursor, stop["start_min"] + stop["duration_min"])
                continue
            new_start = max(stop["start_min"], cursor)
            next_fixed = next((s["start_min"] for s in plan[i + 1:] if s["fixed"]), DAY_END)
            room = next_fixed - new_start
            if room < min(30, stop["duration_min"]):
                changes.append(f"Removed {stop['name']}: no time left for it")
                continue
            length = min(stop["duration_min"], room)
            if new_start != stop["start_min"]:
                changes.append(f"Moved {stop['name']} from {hhmm(stop['start_min'])} "
                               f"to {hhmm(new_start)}")
            if length != stop["duration_min"]:
                changes.append(f"Shortened {stop['name']} to {length} minutes")
            kept.append({**stop, "start_min": new_start, "duration_min": length})
            cursor = new_start + length
        plan = kept
    elif kind == "closure":
        if not substitute(index, indoor_only=False):
            changes.append(f"Removed {plan[index]['name']}: closed and no suitable alternative")
            plan.pop(index)
    elif kind == "weather":
        for i in range(index, len(plan)):
            if plan[i]["indoor"]:
                continue
            if plan[i]["fixed"] or not substitute(i, indoor_only=True):
                warnings.append(f"{plan[i]['name']} is outdoors; no change made. "
                                "Carry rain protection or check before you go.")
    else:
        raise ValueError("Unknown disruption type")

    if not changes and not warnings:
        changes.append("Your plan still works. No change needed.")
    return {"stops": plan, "changes": changes, "warnings": warnings}


# ---------- ScamShield ----------
def fairness(quoted: int, low: int, high: int, quantity: float) -> dict:
    """Score = 100 inside or below the range, else 100 x midpoint / quote."""
    expected_low = round(low * quantity)
    expected_high = round(high * quantity)
    midpoint = (low + high) * quantity / 2
    if quoted <= expected_high:
        score = 100
        verdict = "Within expected range" if quoted >= expected_low else "Below usual range"
    else:
        score = max(1, min(99, round(100 * midpoint / quoted)))
        verdict = ("Slightly above range" if quoted <= expected_high * 1.2
                   else "Potential overcharge")
    return {"score": score, "verdict": verdict, "expected_low": expected_low,
            "expected_high": expected_high, "quoted": quoted,
            "method": "100 if the quote is not above the range; otherwise "
                      "100 x range midpoint / quote."}


# ---------- LocalLens ----------
def recommend(places: list[dict], minutes: int, budget: int, interests: set[str],
              group: int, start_min: int, rain: bool) -> list[dict]:
    results = []
    for place in places:
        total = place["cost"] * group
        end = start_min + place["minutes"]
        if (place["minutes"] > minutes or total > budget
                or start_min < place["open_min"] or end > place["close_min"]):
            continue
        crowd = crowd_estimate(place, start_min, weekend=False, reports=[])
        score = 50.0
        reasons = [f"Fits your time ({place['minutes']} min)",
                   f"Fits your budget (₹{total} for {group})"]
        if place["category"] in interests:
            score += 30
            reasons.append(f"Matches your interest in {place['category']}")
        score += (100 - crowd) * 0.15
        if crowd < 45:
            reasons.append("Likely less crowded")
        if rain:
            score += 15 if place["indoor"] else -25
            if place["indoor"]:
                reasons.append("Indoors, good in rain")
        results.append({**place, "score": round(score, 1), "total_cost": total,
                        "crowd": crowd, "reasons": reasons})
    return sorted(results, key=lambda r: (-r["score"], r["name"]))[:10]


# ---------- CrowdSense ----------
def crowd_estimate(place: dict, minute: int, weekend: bool, reports: list[int]) -> int:
    """0-100 estimate from popularity and time of day, blended with recent reports."""
    hour = minute / 60
    peak = max(0.0, 1 - abs(hour - 14) / 6)          # early afternoon
    evening = max(0.0, 1 - abs(hour - 18) / 2) * 0.4  # smaller evening bump
    base = place["popularity"] * 12 * (0.35 + 0.65 * max(peak, evening))
    base += 8
    if weekend:
        base *= 1.25
    if reports:
        reported = (sum(reports) / len(reports) - 1) * 25
        weight = min(0.7, 0.2 * len(reports))
        base = base * (1 - weight) + reported * weight
    return max(0, min(100, round(base)))


def crowd_label(value: int) -> str:
    return "Low" if value < 40 else "Moderate" if value < 65 else "High"


# ---------- Safety & Local Phrases ----------
_PHRASES = {
    "hindi": [
        {"phrase": "Kitna hua?", "meaning": "How much does this cost?"},
        {"phrase": "Meter se chaliye", "meaning": "Please go by the meter"},
        {"phrase": "Madad kijiye", "meaning": "Please help"},
        {"phrase": "Dhanyavaad", "meaning": "Thank you"},
        {"phrase": "Paani kahan milega?", "meaning": "Where can I get water?"},
    ],
    "marathi": [
        {"phrase": "Kiti jhale?", "meaning": "How much is it?"},
        {"phrase": "Meter ne chala", "meaning": "Please go by the meter"},
        {"phrase": "Madat kara", "meaning": "Please help"},
        {"phrase": "Dhanyavaad", "meaning": "Thank you"},
        {"phrase": "Paani kuthe milel?", "meaning": "Where can I get water?"},
    ],
    "kannada": [
        {"phrase": "Eshtu aaytu?", "meaning": "How much is it?"},
        {"phrase": "Meter haaki", "meaning": "Please turn on the meter"},
        {"phrase": "Sahaya maadi", "meaning": "Please help"},
        {"phrase": "Dhanyavaadagalu", "meaning": "Thank you"},
        {"phrase": "Neeru elli sigutte?", "meaning": "Where can I get water?"},
    ],
    "malayalam": [
        {"phrase": "Ethra aayi?", "meaning": "How much is it?"},
        {"phrase": "Meter idamo?", "meaning": "Can you use the meter?"},
        {"phrase": "Sahayikkamo?", "meaning": "Can you please help?"},
        {"phrase": "Nanni", "meaning": "Thank you"},
        {"phrase": "Vellam evide kittum?", "meaning": "Where can I get water?"},
    ],
}

_CITY_SAFETY = {
    "jaipur": ("hindi", "Agree on auto-rickshaw fare or use app cabs before boarding. Carry water for fort climbs."),
    "agra": ("hindi", "Use official ticket counters or ASI QR codes at the Taj Mahal. Avoid touts near gates."),
    "delhi": ("hindi", "Delhi Metro is the fastest way across the city. Keep belongings zipped in crowded markets."),
    "udaipur": ("hindi", "Old city lanes are narrow; walking or autos work best. Confirm boat prices at the jetty."),
    "mumbai": ("marathi", "Black-and-yellow taxis and autos use meters strictly. Watch tides along Marine Drive."),
    "varanasi": ("hindi", "Confirm private boat duration and price before boarding at the ghats."),
    "bengaluru": ("kannada", "Use Namma Metro to bypass peak traffic. Confirm auto meter before starting."),
    "kochi": ("malayalam", "Use the state water ferry between Fort Kochi and Ernakulam for low-cost crossings."),
}


def safety_info(city: str) -> dict:
    lang, tip = _CITY_SAFETY.get(
        city.strip().lower(),
        ("hindi", "Confirm fares before riding, keep digital copies of IDs, and use official ticket counters."),
    )
    return {
        "city": city,
        "emergency": [
            {"label": "National Emergency", "number": "112"},
            {"label": "Police", "number": "100"},
            {"label": "Ambulance", "number": "108"},
            {"label": "Tourist Helpline (24x7)", "number": "1363"},
        ],
        "tip": tip,
        "language": lang.title(),
        "phrases": _PHRASES[lang],
    }


TRIP_TEMPLATES = [
    {
        "title": "Jaipur Heritage Day",
        "city": "Jaipur",
        "stops": [
            {"name": "Amber Fort", "start_min": 540, "duration_min": 150, "indoor": False, "fixed": False},
            {"name": "Hawa Mahal", "start_min": 720, "duration_min": 60, "indoor": False, "fixed": False},
            {"name": "City Palace", "start_min": 810, "duration_min": 120, "indoor": False, "fixed": True},
            {"name": "Johari Bazaar walk", "start_min": 960, "duration_min": 90, "indoor": False, "fixed": False},
        ],
    },
    {
        "title": "Agra Taj & Fort",
        "city": "Agra",
        "stops": [
            {"name": "Taj Mahal", "start_min": 420, "duration_min": 150, "indoor": False, "fixed": True},
            {"name": "Agra Fort", "start_min": 600, "duration_min": 120, "indoor": False, "fixed": False},
            {"name": "Sadar Bazaar street food", "start_min": 780, "duration_min": 90, "indoor": False, "fixed": False},
        ],
    },
    {
        "title": "Delhi Culture & Food",
        "city": "Delhi",
        "stops": [
            {"name": "Red Fort", "start_min": 570, "duration_min": 120, "indoor": False, "fixed": False},
            {"name": "National Museum", "start_min": 720, "duration_min": 120, "indoor": True, "fixed": False},
            {"name": "Lodhi Garden", "start_min": 900, "duration_min": 75, "indoor": False, "fixed": False},
            {"name": "Chandni Chowk food walk", "start_min": 1020, "duration_min": 120, "indoor": False, "fixed": True},
        ],
    },
    {
        "title": "Mumbai Coastal Walk",
        "city": "Mumbai",
        "stops": [
            {"name": "Gateway of India", "start_min": 540, "duration_min": 60, "indoor": False, "fixed": False},
            {"name": "CSMVS Museum", "start_min": 630, "duration_min": 120, "indoor": True, "fixed": False},
            {"name": "Colaba Causeway", "start_min": 810, "duration_min": 90, "indoor": False, "fixed": False},
            {"name": "Marine Drive promenade", "start_min": 1050, "duration_min": 75, "indoor": False, "fixed": False},
        ],
    },
]


def auto_build_itinerary(places: list[dict], start_min: int, end_min: int,
                         budget: int, interests: set[str], rain: bool) -> list[dict]:
    """Build a conflict-free schedule with 30-min travel buffers."""
    def score_place(p: dict) -> float:
        s = 50.0 + (p["category"] in interests) * 30.0
        if rain:
            s += 20.0 if p["indoor"] else -20.0
        return s - p["popularity"] * 2

    ranked = sorted(places, key=lambda p: (-score_place(p), p["cost"], p["name"]))
    stops: list[dict] = []
    used: set[str] = set()
    cursor = start_min
    spent = 0
    while cursor < end_min and len(stops) < 6:
        picked = None
        for p in ranked:
            if p["name"] in used or spent + p["cost"] > budget:
                continue
            s_time = max(cursor, p["open_min"])
            if s_time + p["minutes"] <= min(end_min, p["close_min"]):
                picked = (p, s_time)
                break
        if picked is None:
            break
        p, s_time = picked
        used.add(p["name"])
        spent += p["cost"]
        stops.append({
            "name": p["name"],
            "start_min": s_time,
            "duration_min": p["minutes"],
            "indoor": bool(p["indoor"]),
            "fixed": False,
            "notes": f"Category: {p['category']}, Est. entry: ₹{p['cost']}",
        })
        cursor = s_time + p["minutes"] + 30
    return stops


CURRENCY_GUIDE = {
    "base": "INR",
    "rates_to_inr": {
        "USD": 84.5,
        "EUR": 91.0,
        "GBP": 107.0,
        "AED": 23.0,
        "SGD": 63.0,
    },
    "tipping": [
        "Restaurants: 5–10% only if a service charge is not already added.",
        "Auto-rickshaws / Taxis: Tipping is optional; rounding up to ₹10–20 is appreciated.",
        "Tour guides: ₹200–500 per half-day if satisfied with the tour.",
        "Hotel porters: ₹50–100 per bag.",
    ],
}
