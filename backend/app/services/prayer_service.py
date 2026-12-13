"""Astronomical prayer time calculations (Egyptian Survey, Makkah, MWL, Karachi)."""

from datetime import date, datetime, timedelta, timezone
import math
from typing import Any


PRAYER_METHODS: dict[str, dict[str, Any]] = {
    "egypt": {
        "label_ar": "الهيئة المصرية العامة للمساحة",
        "fajr_angle": 19.5,
        "isha_angle": 17.5,
        "isha_interval_minutes": None,
        "asr_factor": 1,
    },
    "makkah": {
        "label_ar": "أم القرى (مكة المكرمة)",
        "fajr_angle": 18.5,
        "isha_angle": 0.0,
        "isha_interval_minutes": 90,
        "asr_factor": 1,
    },
    "mwl": {
        "label_ar": "رابطة العالم الإسلامي",
        "fajr_angle": 18.0,
        "isha_angle": 17.0,
        "isha_interval_minutes": None,
        "asr_factor": 1,
    },
    "karachi": {
        "label_ar": "جامعة العلوم الإسلامية بكراتشي",
        "fajr_angle": 18.0,
        "isha_angle": 18.0,
        "isha_interval_minutes": None,
        "asr_factor": 1,
    },
}

CITY_PRESETS: tuple[dict[str, Any], ...] = (
    {"name": "القاهرة", "lat": 30.0444, "lon": 31.2357, "tz": 120, "method": "egypt"},
    {"name": "الجيزة", "lat": 30.0131, "lon": 31.2089, "tz": 120, "method": "egypt"},
    {"name": "الإسكندرية", "lat": 31.2001, "lon": 29.9187, "tz": 120, "method": "egypt"},
    {"name": "المنصورة", "lat": 31.0409, "lon": 31.3785, "tz": 120, "method": "egypt"},
    {"name": "طنطا", "lat": 30.7865, "lon": 31.0004, "tz": 120, "method": "egypt"},
    {"name": "الزقازيق", "lat": 30.5877, "lon": 31.5020, "tz": 120, "method": "egypt"},
    {"name": "السويس", "lat": 29.9668, "lon": 32.5498, "tz": 120, "method": "egypt"},
    {"name": "أسيوط", "lat": 27.1809, "lon": 31.1837, "tz": 120, "method": "egypt"},
    {"name": "الأقصر", "lat": 25.6872, "lon": 32.6396, "tz": 120, "method": "egypt"},
    {"name": "أسوان", "lat": 24.0889, "lon": 32.8998, "tz": 120, "method": "egypt"},
    {"name": "مكة المكرمة", "lat": 21.3891, "lon": 39.8579, "tz": 180, "method": "makkah"},
    {"name": "المدينة المنورة", "lat": 24.5247, "lon": 39.5692, "tz": 180, "method": "makkah"},
    {"name": "الرياض", "lat": 24.7136, "lon": 46.6753, "tz": 180, "method": "makkah"},
    {"name": "دبي", "lat": 25.2048, "lon": 55.2708, "tz": 240, "method": "mwl"},
    {"name": "عمّان", "lat": 31.9454, "lon": 35.9284, "tz": 180, "method": "mwl"},
)

PRAYER_META: tuple[tuple[str, str, bool], ...] = (
    ("fajr", "الفجر", True),
    ("sunrise", "الشروق", False),
    ("dhuhr", "الظهر", True),
    ("asr", "العصر", True),
    ("maghrib", "المغرب", True),
    ("isha", "العشاء", True),
)


def _julian_day(year: int, month: int, day: int) -> float:
    if month <= 2:
        year -= 1
        month += 12
    a = year // 100
    b = 2 - a + (a // 4)
    return int(365.25 * (year + 4716)) + int(30.6001 * (month + 1)) + day + b - 1524.5


def _sun_position(jd: float) -> tuple[float, float]:
    """Return (declination_deg, equation_of_time_hours) for Julian date jd."""
    d = jd - 2451545.0
    g = math.radians((357.529 + 0.98560028 * d) % 360.0)
    q = (280.459 + 0.98564736 * d) % 360.0
    l_deg = (q + 1.915 * math.sin(g) + 0.020 * math.sin(2.0 * g)) % 360.0
    l_rad = math.radians(l_deg)
    e = math.radians(23.439 - 0.00000036 * d)
    ra_deg = math.degrees(math.atan2(math.cos(e) * math.sin(l_rad), math.cos(l_rad))) % 360.0
    decl_deg = math.degrees(math.asin(max(-1.0, min(1.0, math.sin(e) * math.sin(l_rad)))))
    eq_t = (q / 15.0) - (ra_deg / 15.0)
    while eq_t > 12.0:
        eq_t -= 24.0
    while eq_t < -12.0:
        eq_t += 24.0
    return decl_deg, eq_t


def _midday_hour(jd_base: float, day_fraction: float, lon: float, tz_hours: float) -> float:
    _, eq_t = _sun_position(jd_base + day_fraction)
    return (12.0 + tz_hours - (lon / 15.0) - eq_t) % 24.0


def _sun_angle_hour_offset(
    jd_base: float,
    day_fraction: float,
    angle_below_horizon_deg: float,
    lat_deg: float,
) -> float:
    decl_deg, _ = _sun_position(jd_base + day_fraction)
    lat_rad = math.radians(lat_deg)
    decl_rad = math.radians(decl_deg)
    num = -math.sin(math.radians(angle_below_horizon_deg)) - math.sin(lat_rad) * math.sin(decl_rad)
    den = math.cos(lat_rad) * math.cos(decl_rad)
    if abs(den) < 1e-9:
        return 6.0
    cos_ha = max(-1.0, min(1.0, num / den))
    return math.degrees(math.acos(cos_ha)) / 15.0


def _asr_hour_offset(
    jd_base: float,
    day_fraction: float,
    shadow_factor: int,
    lat_deg: float,
) -> float:
    decl_deg, _ = _sun_position(jd_base + day_fraction)
    target_angle_deg = -math.degrees(
        math.atan(1.0 / (shadow_factor + math.tan(math.radians(abs(lat_deg - decl_deg)))))
    )
    return _sun_angle_hour_offset(jd_base, day_fraction, target_angle_deg, lat_deg)


def _format_ar_12h(hour: int, minute: int) -> str:
    suffix = "م" if hour >= 12 else "ص"
    h12 = hour % 12 or 12
    return f"{h12}:{minute:02d} {suffix}"


def format_arabic_remaining(minutes: int) -> str:
    """Format remaining minutes concisely in natural Arabic."""
    if minutes <= 0:
        return "الآن"
    if minutes == 1:
        return "بعد دقيقة واحدة"
    if minutes < 60:
        return f"بعد {minutes} دقيقة"
    hours = minutes // 60
    rem_mins = minutes % 60
    if hours == 1:
        hr_text = "ساعة"
    elif hours == 2:
        hr_text = "ساعتين"
    elif 3 <= hours <= 10:
        hr_text = f"{hours} ساعات"
    else:
        hr_text = f"{hours} ساعة"
    if rem_mins == 0:
        return f"بعد {hr_text}"
    return f"بعد {hr_text} و{rem_mins} دقيقة"


def calculate_prayer_times(
    *,
    target_date: date,
    latitude: float,
    longitude: float,
    timezone_offset_minutes: int,
    method: str = "egypt",
) -> list[dict[str, Any]]:
    """Compute today's 6 astronomical prayer timings with two-pass solar refinement."""
    spec = PRAYER_METHODS.get(method, PRAYER_METHODS["egypt"])
    tz_hours = timezone_offset_minutes / 60.0
    jd_0 = _julian_day(target_date.year, target_date.month, target_date.day)

    def _day_frac(local_hr: float) -> float:
        return (local_hr - tz_hours) / 24.0

    # Pass 1 initial estimates at standard local times
    t_fajr = 5.0
    t_sunrise = 6.5
    t_dhuhr = 12.0
    t_asr = 15.0
    t_maghrib = 17.5
    t_isha = 19.0

    for _ in range(2):
        noon_fajr = _midday_hour(jd_0, _day_frac(t_fajr), longitude, tz_hours)
        t_fajr = noon_fajr - _sun_angle_hour_offset(
            jd_0, _day_frac(t_fajr), float(spec["fajr_angle"]), latitude
        )

        noon_rise = _midday_hour(jd_0, _day_frac(t_sunrise), longitude, tz_hours)
        t_sunrise = noon_rise - _sun_angle_hour_offset(
            jd_0, _day_frac(t_sunrise), 0.833, latitude
        )

        t_dhuhr = _midday_hour(jd_0, _day_frac(t_dhuhr), longitude, tz_hours) + (1.0 / 60.0)

        noon_asr = _midday_hour(jd_0, _day_frac(t_asr), longitude, tz_hours)
        t_asr = noon_asr + _asr_hour_offset(
            jd_0, _day_frac(t_asr), int(spec["asr_factor"]), latitude
        )

        noon_maghrib = _midday_hour(jd_0, _day_frac(t_maghrib), longitude, tz_hours)
        t_maghrib = noon_maghrib + _sun_angle_hour_offset(
            jd_0, _day_frac(t_maghrib), 0.833, latitude
        )

        if spec["isha_interval_minutes"] is not None:
            t_isha = t_maghrib + (int(spec["isha_interval_minutes"]) / 60.0)
        else:
            noon_isha = _midday_hour(jd_0, _day_frac(t_isha), longitude, tz_hours)
            t_isha = noon_isha + _sun_angle_hour_offset(
                jd_0, _day_frac(t_isha), float(spec["isha_angle"]), latitude
            )

    raw_hours = {
        "fajr": t_fajr,
        "sunrise": t_sunrise,
        "dhuhr": t_dhuhr,
        "asr": t_asr,
        "maghrib": t_maghrib,
        "isha": t_isha,
    }

    tz_obj = timezone(timedelta(minutes=timezone_offset_minutes))
    results: list[dict[str, Any]] = []
    for key, name_ar, notifiable in PRAYER_META:
        hrs = raw_hours[key] % 24.0
        total_minutes = round(hrs * 60) % 1440
        hh, mm = divmod(total_minutes, 60)
        dt_local = datetime(
            target_date.year, target_date.month, target_date.day, hh, mm, 0, tzinfo=tz_obj
        )
        results.append(
            {
                "key": key,
                "name_ar": name_ar,
                "notifiable": notifiable,
                "time_24": f"{hh:02d}:{mm:02d}",
                "time_12": _format_ar_12h(hh, mm),
                "iso": dt_local.isoformat(),
            }
        )
    return results


def get_prayer_schedule_for_user(
    *,
    settings: dict[str, Any],
    timezone_offset_minutes: int,
    now_utc: datetime | None = None,
) -> dict[str, Any]:
    """Compute today's prayers, identify the upcoming prayer, and package settings + city catalog."""
    now = now_utc or datetime.now(timezone.utc)
    tz_obj = timezone(timedelta(minutes=timezone_offset_minutes))
    now_local = now.astimezone(tz_obj)
    today_date = now_local.date()
    tomorrow_date = today_date + timedelta(days=1)

    lat = float(settings.get("latitude", 30.0444))
    lon = float(settings.get("longitude", 31.2357))
    method = str(settings.get("method") or "egypt")

    today_prayers = calculate_prayer_times(
        target_date=today_date,
        latitude=lat,
        longitude=lon,
        timezone_offset_minutes=timezone_offset_minutes,
        method=method,
    )
    tomorrow_prayers = calculate_prayer_times(
        target_date=tomorrow_date,
        latitude=lat,
        longitude=lon,
        timezone_offset_minutes=timezone_offset_minutes,
        method=method,
    )

    enabled_set = set(settings.get("enabled_prayers") or ["fajr", "dhuhr", "asr", "maghrib", "isha"])
    next_prayer: dict[str, Any] | None = None
    for item in [*today_prayers, *tomorrow_prayers]:
        item["enabled_for_notify"] = bool(item["notifiable"] and item["key"] in enabled_set)
        if not item["notifiable"]:
            continue
        p_dt = datetime.fromisoformat(str(item["iso"]))
        diff_mins = int((p_dt - now_local).total_seconds() // 60)
        if p_dt > now_local and next_prayer is None:
            next_prayer = {
                **item,
                "remaining_minutes": max(1, diff_mins),
                "remaining_label": format_arabic_remaining(max(1, diff_mins)),
            }

    return {
        "local_date": today_date.isoformat(),
        "timezone_offset_minutes": timezone_offset_minutes,
        "next_prayer": next_prayer,
        "prayers": today_prayers,
        "settings": {
            "city_name": settings.get("city_name", "القاهرة"),
            "latitude": lat,
            "longitude": lon,
            "method": method,
            "method_label_ar": PRAYER_METHODS.get(method, PRAYER_METHODS["egypt"])["label_ar"],
            "notify_enabled": bool(settings.get("notify_enabled", False)),
            "lead_minutes": int(settings.get("lead_minutes", 0)),
            "enabled_prayers": list(enabled_set),
        },
        "cities": list(CITY_PRESETS),
        "methods": [
            {"key": k, "label_ar": v["label_ar"]} for k, v in PRAYER_METHODS.items()
        ],
    }
