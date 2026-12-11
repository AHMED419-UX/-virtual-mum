"""Privacy-preserving Friend Radar service using approximate distance bucketing."""

from datetime import datetime, timedelta, timezone
import math
from typing import Any

from ..database import Database


def haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Compute great-circle distance in meters between two WGS84 coordinates."""
    radius = 6371000.0
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    d_phi = math.radians(lat2 - lat1)
    d_lam = math.radians(lon2 - lon1)
    a = (
        math.sin(d_phi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(d_lam / 2.0) ** 2
    )
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a))
    return radius * c


def approximate_distance_bucket(meters: float) -> str:
    """Never expose raw coordinates to unapproved peers; return coarse proximity bands."""
    if meters < 200:
        return "~200m"
    if meters < 500:
        return "~500m"
    if meters < 1000:
        return "~1 km"
    km = max(1, round(meters / 1000.0))
    return f"~{km} km"


def is_night_privacy_active(
    *,
    radar_night_hide: bool,
    timezone_offset_minutes: int = 120,
    now_utc: datetime | None = None,
) -> bool:
    """Auto-hide users from Friend Radar between 23:00 and 06:00 local time."""
    if not radar_night_hide:
        return False
    now = now_utc or datetime.now(timezone.utc)
    local_dt = now + timedelta(minutes=int(timezone_offset_minutes))
    return local_dt.hour >= 23 or local_dt.hour < 6


class RadarService:
    """Manages opt-in nearby discovery, friend requests, and mutual time-boxed location sharing."""

    def __init__(self, db: Database) -> None:
        self.db = db

    def update_presence(
        self,
        user_id: str,
        latitude: float,
        longitude: float,
        current_goal: str | None,
        is_visible: bool,
        *,
        now_utc: datetime | None = None,
    ) -> dict[str, Any]:
        user = self.db.get_user(user_id)
        if not user:
            raise KeyError("User not found.")
        if is_visible and not user["radar_opt_in"]:
            raise PermissionError(
                "User must enable radar_opt_in consent before appearing on Friend Radar."
            )
        if is_visible and not user.get("age_verified_18"):
            raise PermissionError(
                "Age confirmation (18+) is required before appearing on Friend Radar."
            )
        night_hidden = is_visible and is_night_privacy_active(
            radar_night_hide=bool(user.get("radar_night_hide", True)),
            timezone_offset_minutes=int(user.get("timezone_offset_minutes", 120)),
            now_utc=now_utc,
        )
        effective_visible = bool(is_visible and not night_hidden)
        res = self.db.upsert_radar_location(
            user_id=user_id,
            latitude=latitude,
            longitude=longitude,
            current_goal=current_goal,
            is_visible=effective_visible,
        )
        res["hidden_for_night_privacy"] = night_hidden
        return res

    def discover_nearby(
        self,
        user_id: str,
        latitude: float,
        longitude: float,
        radius_km: float = 5.0,
        *,
        now_utc: datetime | None = None,
    ) -> list[dict[str, Any]]:
        user = self.db.get_user(user_id)
        if not user:
            raise KeyError("User not found.")
        if not user["radar_opt_in"]:
            raise PermissionError("Enable radar_opt_in to discover nearby users.")
        if not user.get("age_verified_18"):
            raise PermissionError("Age confirmation (18+) is required for Friend Radar.")

        friendships = self.db.list_friendships(user_id)
        friend_map: dict[str, dict[str, Any]] = {}
        now = now_utc or datetime.now(timezone.utc)
        for f in friendships:
            other_id = (
                f["addressee_id"]
                if f["requester_id"] == user_id
                else f["requester_id"]
            )
            friend_map[other_id] = f

        nearby: list[dict[str, Any]] = []
        for candidate in self.db.list_visible_radar_users(exclude_user_id=user_id):
            if is_night_privacy_active(
                radar_night_hide=bool(candidate.get("radar_night_hide", 1)),
                timezone_offset_minutes=int(candidate.get("timezone_offset_minutes", 120)),
                now_utc=now,
            ):
                continue
            dist_m = haversine_meters(
                latitude, longitude, candidate["latitude"], candidate["longitude"]
            )
            if dist_m > radius_km * 1000.0:
                continue

            friendship = friend_map.get(candidate["user_id"])
            friendship_status = friendship["status"] if friendship else "none"
            exact_allowed = False
            if (
                friendship
                and friendship["status"] == "accepted"
                and friendship["share_exact_location"]
                and friendship["location_expires_at"]
            ):
                try:
                    exp = datetime.fromisoformat(friendship["location_expires_at"])
                    exact_allowed = exp > now
                except ValueError:
                    exact_allowed = False

            entry: dict[str, Any] = {
                "user_id": candidate["user_id"],
                "display_name": candidate["display_name"],
                "distance_label": approximate_distance_bucket(dist_m),
                "current_goal": candidate["current_goal"],
                "friendship_status": friendship_status,
                "friendship_id": friendship["id"] if friendship else None,
                "exact_location": (
                    {
                        "latitude": candidate["latitude"],
                        "longitude": candidate["longitude"],
                    }
                    if exact_allowed
                    else None
                ),
            }
            nearby.append(entry)

        return nearby

    @staticmethod
    def compute_expiry_iso(duration_minutes: int) -> str:
        return (
            datetime.now(timezone.utc) + timedelta(minutes=duration_minutes)
        ).isoformat()
