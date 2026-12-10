"""Comprehensive integration tests for Virtual Mum backend API."""

from pathlib import Path
from typing import Any, Callable

from fastapi.testclient import TestClient

from app.config import Settings
from app.database import Database
from app.main import create_app


class FakeGeminiClient:
    """Deterministic AI test double exercising tool calling, embeddings, and persona drift."""

    def __init__(self) -> None:
        self.calls: list[dict[str, Any]] = []

    def embed_text(self, text: str) -> list[float] | None:
        lower = text.lower()
        return [
            1.0 if ("study" in lower or "أذاكر" in lower or "امتحان" in lower) else 0.1,
            1.0 if ("coffee" in lower or "قهوة" in lower) else 0.1,
            float(min(len(text), 100)) / 100.0,
        ]

    def run_chat_turn(
        self,
        *,
        system_instruction: str,
        user_text: str,
        recent_messages: list[dict[str, Any]],
        image_base64: str | None,
        image_mime_type: str | None,
        audio_base64: str | None,
        audio_mime_type: str | None,
        tool_executor: Callable[[str, dict[str, Any]], dict[str, Any]],
    ) -> str:
        self.calls.append(
            {
                "system_instruction": system_instruction,
                "user_text": user_text,
                "has_image": bool(image_base64),
                "has_audio": bool(audio_base64),
            }
        )
        if "فكرني" in user_text or "remind" in user_text.lower():
            tool_executor(
                "create_reminder",
                {
                    "title": "مذاكرة الفصل الأول",
                    "due_at_iso": "2026-12-11T20:00:00+02:00",
                    "notes": "بالتوفيق يا بطل",
                },
            )
            tool_executor(
                "save_memory",
                {
                    "category": "goal",
                    "content": "يذاكر يوميًا الساعة 8 مساءً",
                    "importance": 4,
                },
            )
            return "تم! فكرتك وحفظت لك تذكير مذاكرة الفصل الأول بكرة الساعة 8 بالليل."
        if image_base64:
            return "شايفة صورة جدول المذاكرة، نقدر نرتب مواعيدك منه!"
        if audio_base64:
            return "سمعت رسالتك الصوتية، أنا معاكي خطوة بخطوة."
        return "أهلاً بك يا أحمد، يومك ماشي إزاي؟"

    def evolve_persona_and_memories(
        self,
        *,
        current_traits: dict[str, Any],
        user_text: str,
        assistant_reply: str,
        reminder_stats: dict[str, int],
    ) -> dict[str, Any]:
        return {
            "humor_delta": 1,
            "formality_delta": -1,
            "response_length": "concise",
            "encouragement_style": "playful_upbeat",
            "preferred_language": "ar_eg",
            "extracted_memories": [
                {
                    "category": "preference",
                    "content": "يفضل الردود المختصرة والودودة",
                    "importance": 3,
                }
            ],
        }


def _build_client(tmp_path: Path) -> tuple[TestClient, FakeGeminiClient]:
    db = Database(str(tmp_path / "test_virtual_mum.db"))
    fake_ai = FakeGeminiClient()
    app = create_app(
        db=db,
        ai_client=fake_ai,
        settings=Settings(gemini_api_key="test-key", sqlite_db_path=str(tmp_path / "x.db")),
    )
    return TestClient(app), fake_ai


def test_full_companion_flow(tmp_path: Path) -> None:
    client, fake_ai = _build_client(tmp_path)

    # 1. Create user
    res = client.post(
        "/users",
        json={
            "display_name": "أحمد",
            "locale": "ar_eg",
            "baseline_role": "warm_companion",
            "radar_opt_in": True,
            "location_consent": True,
        },
    )
    assert res.status_code == 200
    user_id = res.json()["user"]["id"]

    # 2. Chat triggers create_reminder + save_memory + bounded persona update
    chat_res = client.post(
        "/chat",
        json={"user_id": user_id, "message": "فكرني بكرة الساعة 8 أذاكر"},
    )
    assert chat_res.status_code == 200
    body = chat_res.json()
    assert len(body["created_reminders"]) == 1
    assert len(body["saved_memories"]) >= 1
    persona_after = client.get(f"/users/{user_id}/persona").json()
    assert persona_after["traits"]["humor_level"] == 3  # 2 + 1 bounded delta
    assert persona_after["traits"]["response_length"] == "concise"
    assert "NEVER infer or claim certainty about a person's emotions" in fake_ai.calls[0]["system_instruction"]

    # 3. Reminders Done / Pass / Snooze + proactive followup
    rem_id = body["created_reminders"][0]["id"]
    s1 = client.post(f"/reminders/{rem_id}/action", json={"action": "snooze", "snooze_minutes": 15})
    assert s1.status_code == 200
    assert s1.json()["reminder"]["snooze_count"] == 1
    assert s1.json()["followup_suggestion"] is None

    s2 = client.post(f"/reminders/{rem_id}/action", json={"action": "pass"})
    assert s2.status_code == 200
    assert s2.json()["reminder"]["status"] == "passed"
    assert s2.json()["followup_suggestion"] is not None

    d1 = client.post(f"/reminders/{rem_id}/action", json={"action": "done"})
    assert d1.status_code == 200
    assert d1.json()["reminder"]["status"] == "done"

    # 4. Incognito chat does NOT leak memories
    before_count = len(client.get(f"/users/{user_id}/memories").json()["memories"])
    incog = client.post(
        "/chat",
        json={
            "user_id": user_id,
            "message": "فكرني بحاجة سرية",
            "is_incognito": True,
        },
    )
    assert incog.status_code == 200
    assert incog.json()["is_incognito"] is True
    after_count = len(client.get(f"/users/{user_id}/memories").json()["memories"])
    assert after_count == before_count

    # 5. Memory Vault CRUD
    mem_id = body["saved_memories"][0]["id"]
    upd = client.patch(f"/memories/{mem_id}", json={"content": "يذاكر الساعة 9 مساءً", "user_verified": True})
    assert upd.status_code == 200
    assert upd.json()["memory"]["user_verified"] is True
    del_res = client.delete(f"/memories/{mem_id}")
    assert del_res.status_code == 200

    # 6. Crisis safety guardrail overrides chat safely
    crisis = client.post(
        "/chat",
        json={"user_id": user_id, "message": "أنا مش عايز أعيش وأفكر في الانتحار"},
    )
    assert crisis.status_code == 200
    assert crisis.json()["crisis_support"] is not None
    assert len(crisis.json()["crisis_support"]["actions"]) >= 1


def test_emergency_sos_and_privacy_radar(tmp_path: Path) -> None:
    client, _ = _build_client(tmp_path)

    u1 = client.post(
        "/users",
        json={"display_name": "أحمد", "radar_opt_in": True, "location_consent": True},
    ).json()["user"]["id"]
    u2 = client.post(
        "/users",
        json={"display_name": "سارة", "radar_opt_in": True, "location_consent": True},
    ).json()["user"]["id"]

    # Emergency contact & SOS requires consent
    client.post(
        "/emergency-contacts",
        json={
            "user_id": u1,
            "contact_name": "والدتي",
            "phone_number": "+201000000000",
            "relation": "Mother",
            "priority": 1,
        },
    )
    denied = client.post(
        "/sos/trigger",
        json={
            "user_id": u1,
            "latitude": 30.0444,
            "longitude": 31.2357,
            "location_consent_confirmed": False,
        },
    )
    assert denied.status_code == 403

    allowed = client.post(
        "/sos/trigger",
        json={
            "user_id": u1,
            "latitude": 30.0444,
            "longitude": 31.2357,
            "location_consent_confirmed": True,
        },
    )
    assert allowed.status_code == 200
    assert len(allowed.json()["contacts"]) == 1
    assert "maps.google.com" in allowed.json()["maps_pin_url"]

    # Friend Radar hides exact location until mutual acceptance + sharing enabled
    client.post(
        "/radar/presence",
        json={
            "user_id": u1,
            "latitude": 30.0444,
            "longitude": 31.2357,
            "current_goal": "مذاكرة Flutter",
            "is_visible": True,
        },
    )
    client.post(
        "/radar/presence",
        json={
            "user_id": u2,
            "latitude": 30.0460,
            "longitude": 31.2370,
            "current_goal": "مراجعة الخوارزميات",
            "is_visible": True,
        },
    )

    nearby_before = client.get(
        "/radar/nearby",
        params={"user_id": u1, "latitude": 30.0444, "longitude": 31.2357},
    ).json()["nearby_users"]
    assert len(nearby_before) == 1
    assert nearby_before[0]["distance_label"] == "~500m"
    assert nearby_before[0]["exact_location"] is None

    # Friend request -> accept -> enable mutual live sharing
    fr = client.post(
        "/friends/request", json={"requester_id": u1, "addressee_id": u2}
    ).json()["friendship"]
    client.post(
        f"/friends/{fr['id']}/respond",
        json={"user_id": u2, "decision": "accepted"},
    )
    client.patch(
        f"/friends/{fr['id']}/location-sharing",
        json={"user_id": u2, "share_exact_location": True, "duration_minutes": 30},
    )

    nearby_after = client.get(
        "/radar/nearby",
        params={"user_id": u1, "latitude": 30.0444, "longitude": 31.2357},
    ).json()["nearby_users"]
    assert nearby_after[0]["friendship_status"] == "accepted"
    assert nearby_after[0]["exact_location"] is not None


def test_health_multipart_goals_and_reset(tmp_path: Path) -> None:
    client, fake_ai = _build_client(tmp_path)

    health = client.get("/health")
    assert health.status_code == 200
    assert health.json()["gemini_chat_model"] == "gemini-3.5-flash-lite"

    user_id = client.post(
        "/users",
        json={"display_name": "ليلى", "locale": "ar_eg", "baseline_role": "calm_organizer"},
    ).json()["user"]["id"]

    # Multipart image upload
    mp = client.post(
        "/chat/multipart",
        data={"user_id": user_id, "message": "اقرئي الصورة دي"},
        files={"image": ("schedule.jpg", b"fake-jpeg-bytes", "image/jpeg")},
    )
    assert mp.status_code == 200
    assert "جدول" in mp.json()["reply"]
    assert fake_ai.calls[-1]["has_image"] is True

    # Multipart audio upload
    aud = client.post(
        "/chat/multipart",
        data={"user_id": user_id, "message": ""},
        files={"audio": ("voice.mp3", b"fake-audio-bytes", "audio/mp3")},
    )
    assert aud.status_code == 200
    assert fake_ai.calls[-1]["has_audio"] is True

    # Shared goals
    goal = client.post(
        "/goals",
        json={"user_id": user_id, "title": "إنهاء فصل الذكاء الاصطناعي", "category": "study"},
    )
    assert goal.status_code == 200
    goals = client.get(f"/users/{user_id}/goals").json()["goals"]
    assert len(goals) == 1

    # Persona switch to roasting_mum and reset
    roast = client.patch(
        f"/users/{user_id}/persona/baseline",
        json={"baseline_role": "roasting_mum"},
    )
    assert roast.status_code == 200
    assert roast.json()["persona"]["traits"]["encouragement_style"] == "tough_love_roast"
    assert roast.json()["user"]["baseline_role"] == "roasting_mum"

    roast_chat = client.post(
        "/chat",
        json={"user_id": user_id, "message": "مكسل أذاكر"},
    )
    assert roast_chat.status_code == 200
    assert "ROASTING" in fake_ai.calls[-1]["system_instruction"]

    reset = client.post(f"/users/{user_id}/persona/reset")
    assert reset.status_code == 200
    assert reset.json()["traits"]["encouragement_style"] == "tough_love_roast"

    cleared = client.delete(f"/users/{user_id}/memories")
    assert cleared.status_code == 200
    assert client.get(f"/users/{user_id}/memories").json()["memories"] == []


def test_postgres_url_parser_and_sql_placeholder_compat(tmp_path: Path) -> None:
    from app.database import _CompatConn, _parse_postgres_url

    parsed = _parse_postgres_url(
        "postgresql://myuser:p%40ss@ep-demo.neon.tech:5432/neondb?sslmode=require"
    )
    assert parsed["user"] == "myuser"
    assert parsed["password"] == "p@ss"
    assert parsed["host"] == "ep-demo.neon.tech"
    assert parsed["database"] == "neondb"
    assert "ssl_context" in parsed

    # Verify SQL placeholder translation (? -> %s) in Postgres mode
    recorded: list[tuple[str, tuple[Any, ...]]] = []

    class _FakeRawCursor:
        description = [("id",)]
        rowcount = 1

        def execute(self, sql: str, params: tuple[Any, ...]) -> None:
            recorded.append((sql, params))

        def fetchone(self) -> tuple[str]:
            return ("u1",)

        def fetchall(self) -> list[tuple[str]]:
            return [("u1",)]

    class _FakeRawConn:
        def cursor(self) -> _FakeRawCursor:
            return _FakeRawCursor()

    compat = _CompatConn(_FakeRawConn(), is_postgres=True)
    cur = compat.execute("SELECT id FROM users WHERE id = ?", ("u1",))
    assert recorded[0][0] == "SELECT id FROM users WHERE id = %s"
    assert cur.fetchone() == {"id": "u1"}

    s = Settings(postgres_url="postgresql://u:p@host/db")
    assert s.effective_database_url == "postgresql://u:p@host/db"
