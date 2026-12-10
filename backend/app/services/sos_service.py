"""Hybrid Emergency SOS service with consent verification and nearest hospital lookup."""

from typing import Any
import httpx

from ..config import Settings
from ..database import Database
from .radar_service import haversine_meters


_DEFAULT_EMERGENCY_DIRECTORY: list[dict[str, Any]] = [
    {
        "name": "الإسعاف الطارئ (Emergency Ambulance)",
        "phone": "123",
        "type": "emergency_service",
    },
    {
        "name": "شرطة النجدة (Emergency Police)",
        "phone": "122",
        "type": "emergency_service",
    },
    {
        "name": "الخط الساخن للصحة النفسية (Mental Health Support)",
        "phone": "16328",
        "type": "support_helpline",
    },
]


class SosService:
    """Coordinates SOS logging, trusted contact alert payloads, and hospital lookup."""

    def __init__(self, db: Database, settings: Settings) -> None:
        self.db = db
        self.settings = settings

    async def find_nearest_hospitals(
        self, latitude: float, longitude: float
    ) -> dict[str, Any]:
        """Use Google Places API if configured; otherwise provide maps query + official emergency lines."""
        maps_search_url = (
            f"https://www.google.com/maps/search/hospital/@{latitude},{longitude},15z"
        )
        hospitals: list[dict[str, Any]] = []

        if self.settings.google_places_api_key:
            try:
                async with httpx.AsyncClient(timeout=8.0) as client:
                    resp = await client.post(
                        "https://places.googleapis.com/v1/places:searchNearby",
                        headers={
                            "X-Goog-Api-Key": self.settings.google_places_api_key,
                            "X-Goog-FieldMask": (
                                "places.displayName,places.formattedAddress,"
                                "places.location,places.nationalPhoneNumber"
                            ),
                        },
                        json={
                            "includedTypes": ["hospital"],
                            "maxResultCount": 5,
                            "locationRestriction": {
                                "circle": {
                                    "center": {
                                        "latitude": latitude,
                                        "longitude": longitude,
                                    },
                                    "radius": 5000.0,
                                }
                            },
                        },
                    )
                    if resp.status_code == 200:
                        for place in resp.json().get("places", []):
                            loc = place.get("location", {})
                            plat = loc.get("latitude")
                            plon = loc.get("longitude")
                            dist_m = (
                                round(haversine_meters(latitude, longitude, plat, plon))
                                if plat is not None and plon is not None
                                else None
                            )
                            hospitals.append(
                                {
                                    "name": place.get("displayName", {}).get("text", "Hospital"),
                                    "address": place.get("formattedAddress", ""),
                                    "phone": place.get("nationalPhoneNumber"),
                                    "distance_meters": dist_m,
                                }
                            )
            except Exception:
                hospitals = []

        return {
            "hospitals": hospitals,
            "maps_search_url": maps_search_url,
            "emergency_numbers": _DEFAULT_EMERGENCY_DIRECTORY,
            "disclaimer": (
                "Virtual Mum helps alert your trusted contacts and locate nearby hospitals, "
                "but it is NOT a substitute for official emergency services."
            ),
        }

    async def trigger_sos(
        self,
        *,
        user_id: str,
        latitude: float,
        longitude: float,
        location_consent_confirmed: bool,
        custom_message: str | None,
    ) -> dict[str, Any]:
        user = self.db.get_user(user_id)
        if not user:
            raise KeyError("User not found.")
        if not location_consent_confirmed:
            raise PermissionError(
                "Explicit user location consent is required before sending GPS coordinates."
            )

        contacts = self.db.list_emergency_contacts(user_id)
        maps_pin_url = f"https://maps.google.com/?q={latitude},{longitude}"
        sos_text = (
            custom_message.strip()
            if custom_message and custom_message.strip()
            else f"تنبيه طوارئ من {user['display_name']} عبر Virtual Mum! موقعي الحالي: {maps_pin_url}"
        )

        event = self.db.log_sos_event(
            user_id=user_id,
            latitude=latitude,
            longitude=longitude,
            message=sos_text,
            notified_contacts=contacts,
        )
        nearest = await self.find_nearest_hospitals(latitude, longitude)

        return {
            "sos_event": event,
            "maps_pin_url": maps_pin_url,
            "sms_fallback_body": sos_text,
            "contacts": contacts,
            "nearest_care": nearest,
        }
