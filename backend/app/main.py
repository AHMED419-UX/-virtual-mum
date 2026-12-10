"""FastAPI application for Virtual Mum backend."""

import base64
from datetime import datetime, timedelta, timezone
import os
from pathlib import Path
import sys
from typing import Any

# Allow running cleanly with local .deps folder on systems where venv shims are restricted
_DEPS_DIR = Path(__file__).resolve().parent.parent / ".deps"
if _DEPS_DIR.exists() and str(_DEPS_DIR) not in sys.path:
    sys.path.insert(0, str(_DEPS_DIR))

from fastapi import BackgroundTasks, FastAPI, File, Form, HTTPException, Query, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from .config import Settings, get_settings
from .database import Database
from .gemini_service import (
    AIClientProtocol,
    GeminiAIClient,
    GeminiNotConfiguredError,
)
from .models import (
    ChatRequest,
    ChatResponse,
    EmergencyContactCreateRequest,
    FriendLocationShareUpdate,
    FriendRequestCreate,
    FriendRequestRespond,
    MemoryCreateRequest,
    MemoryUpdateRequest,
    PersonaBaselineUpdateRequest,
    RadarPresenceRequest,
    ReminderActionRequest,
    ReminderCreateRequest,
    SharedGoalCreateRequest,
    SosTriggerRequest,
    UserCreateRequest,
    UserUpdateConsentRequest,
)
from .services.chat_service import ChatService
from .services.radar_service import RadarService
from .services.sos_service import SosService


def create_app(
    *,
    db: Database | None = None,
    ai_client: AIClientProtocol | None = None,
    settings: Settings | None = None,
) -> FastAPI:
    """Build and configure the FastAPI instance."""
    cfg = settings or get_settings()
    database = db or Database(
        cfg.effective_sqlite_path, database_url=cfg.effective_database_url
    )
    radar_service = RadarService(database)
    sos_service = SosService(database, cfg)

    app = FastAPI(
        title="Virtual Mum API",
        description="Adaptive Multimodal AI Companion Backend (Flutter + Gemini + Real Persistence)",
        version="1.0.0",
    )
    app.add_middleware(
        CORSMiddleware,
        allow_origins=["*"],
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    cached_gemini_client: AIClientProtocol | None = None

    def _get_ai_client() -> AIClientProtocol:
        nonlocal cached_gemini_client
        if ai_client is not None:
            return ai_client
        if cached_gemini_client is None:
            cached_gemini_client = GeminiAIClient(cfg)
        return cached_gemini_client

    @app.get("/health")
    def health() -> dict[str, Any]:
        return {
            "status": "ok",
            "database_backend": database.backend_name,
            "gemini_configured": bool(
                cfg.gemini_api_key or os.getenv("GEMINI_API_KEY", "")
            ),
            "gemini_chat_model": cfg.gemini_chat_model,
            "gemini_embedding_model": cfg.gemini_embedding_model,
        }

    # --- Users & Onboarding ---
    @app.post("/users")
    def create_user(req: UserCreateRequest) -> dict[str, Any]:
        user = database.create_user(
            display_name=req.display_name,
            locale=req.locale,
            baseline_role=req.baseline_role,
            radar_opt_in=req.radar_opt_in,
            incognito_default=req.incognito_default,
            location_consent=req.location_consent,
        )
        persona = database.get_persona(user["id"])
        return {"user": user, "persona": persona}

    @app.get("/users")
    def list_users() -> dict[str, Any]:
        return {"users": database.list_users()}

    @app.get("/users/{user_id}")
    def get_user(user_id: str) -> dict[str, Any]:
        user = database.get_user(user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        return {"user": user, "persona": database.get_persona(user_id)}

    @app.patch("/users/{user_id}/consent")
    def update_consents(user_id: str, req: UserUpdateConsentRequest) -> dict[str, Any]:
        updated = database.update_user_consents(
            user_id,
            radar_opt_in=req.radar_opt_in,
            incognito_default=req.incognito_default,
            location_consent=req.location_consent,
        )
        if not updated:
            raise HTTPException(status_code=404, detail="User not found")
        return {"user": updated}

    # --- Adaptive Personality ---
    @app.get("/users/{user_id}/persona")
    def get_persona(user_id: str) -> dict[str, Any]:
        persona = database.get_persona(user_id)
        if not persona:
            raise HTTPException(status_code=404, detail="Persona not found")
        return persona

    @app.post("/users/{user_id}/persona/reset")
    def reset_persona(user_id: str) -> dict[str, Any]:
        persona = database.reset_persona(user_id)
        if not persona:
            raise HTTPException(status_code=404, detail="User not found")
        return persona

    @app.patch("/users/{user_id}/persona/baseline")
    def update_persona_baseline(
        user_id: str, req: PersonaBaselineUpdateRequest
    ) -> dict[str, Any]:
        persona = database.set_baseline_role(user_id, req.baseline_role)
        if not persona:
            raise HTTPException(status_code=404, detail="User not found")
        return {"user": database.get_user(user_id), "persona": persona}

    # --- AI Chat (JSON + Multipart Multimodal) ---
    @app.post("/chat", response_model=ChatResponse)
    def chat(req: ChatRequest, background_tasks: BackgroundTasks) -> ChatResponse:
        try:
            service = ChatService(database, _get_ai_client())
            is_serverless = bool(os.getenv("VERCEL"))
            response = service.handle_chat(req, defer_evolution=not is_serverless)
            if (
                not is_serverless
                and not response.is_incognito
                and response.crisis_support is None
                and req.message.strip()
            ):
                background_tasks.add_task(
                    service.run_post_turn_evolution,
                    user_id=req.user_id,
                    user_text=req.message,
                    reply_text=response.reply,
                )
            return response
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        except GeminiNotConfiguredError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except Exception as exc:
            raise HTTPException(
                status_code=503,
                detail=f"تعذر الحصول على رد من Gemini حاليًا، حاول مرة أخرى بعد لحظة: {exc}",
            ) from exc

    @app.post("/chat/multipart", response_model=ChatResponse)
    async def chat_multipart(
        background_tasks: BackgroundTasks,
        user_id: str = Form(...),
        message: str = Form(""),
        is_incognito: bool | None = Form(None),
        client_timezone_iso: str | None = Form(None),
        image: UploadFile | None = File(None),
        audio: UploadFile | None = File(None),
    ) -> ChatResponse:
        img_b64 = None
        img_mime = None
        if image is not None:
            raw = await image.read()
            img_b64 = base64.b64encode(raw).decode("utf-8")
            img_mime = image.content_type or "image/jpeg"

        aud_b64 = None
        aud_mime = None
        if audio is not None:
            raw = await audio.read()
            aud_b64 = base64.b64encode(raw).decode("utf-8")
            aud_mime = audio.content_type or "audio/mp3"

        req = ChatRequest(
            user_id=user_id,
            message=message,
            is_incognito=is_incognito,
            image_base64=img_b64,
            image_mime_type=img_mime,
            audio_base64=aud_b64,
            audio_mime_type=aud_mime,
            client_timezone_iso=client_timezone_iso,
        )
        return chat(req, background_tasks)

    @app.get("/users/{user_id}/messages")
    def get_messages(
        user_id: str, limit: int = Query(default=30, ge=1, le=200)
    ) -> dict[str, Any]:
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {
            "messages": database.list_recent_messages(
                user_id, limit=limit, include_incognito=True
            )
        }

    # --- Memory Vault ---
    @app.get("/users/{user_id}/memories")
    def list_memories(user_id: str) -> dict[str, Any]:
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"memories": database.list_memories(user_id)}

    @app.post("/memories")
    def create_memory(req: MemoryCreateRequest) -> dict[str, Any]:
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        emb = None
        try:
            emb = _get_ai_client().embed_text(req.content)
        except Exception:
            emb = None
        mem = database.add_memory(
            user_id=req.user_id,
            category=req.category,
            content=req.content,
            importance=req.importance,
            embedding=emb,
            user_verified=req.user_verified,
        )
        return {"memory": mem}

    @app.patch("/memories/{memory_id}")
    def update_memory(memory_id: str, req: MemoryUpdateRequest) -> dict[str, Any]:
        emb = None
        if req.content:
            try:
                emb = _get_ai_client().embed_text(req.content)
            except Exception:
                emb = None
        mem = database.update_memory(
            memory_id,
            category=req.category,
            content=req.content,
            importance=req.importance,
            embedding=emb,
            user_verified=req.user_verified,
        )
        if not mem:
            raise HTTPException(status_code=404, detail="Memory not found")
        return {"memory": mem}

    @app.delete("/memories/{memory_id}")
    def delete_memory(memory_id: str) -> dict[str, Any]:
        if not database.delete_memory(memory_id):
            raise HTTPException(status_code=404, detail="Memory not found")
        return {"deleted": True}

    @app.delete("/users/{user_id}/memories")
    def clear_memories(user_id: str) -> dict[str, Any]:
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        count = database.clear_memories(user_id)
        return {"deleted_count": count}

    # --- Smart Reminders (Done / Pass / Snooze + Gentle Follow-up) ---
    @app.get("/users/{user_id}/reminders")
    def list_reminders(
        user_id: str, status: str | None = Query(default=None)
    ) -> dict[str, Any]:
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"reminders": database.list_reminders(user_id, status=status)}

    @app.post("/reminders")
    def create_reminder(req: ReminderCreateRequest) -> dict[str, Any]:
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        rem = database.create_reminder(
            user_id=req.user_id,
            title=req.title,
            due_at=req.due_at,
            notes=req.notes,
        )
        return {"reminder": rem}

    @app.post("/reminders/{reminder_id}/action")
    def reminder_action(reminder_id: str, req: ReminderActionRequest) -> dict[str, Any]:
        new_due_at = None
        if req.action == "snooze":
            new_due_at = (
                datetime.now(timezone.utc) + timedelta(minutes=req.snooze_minutes)
            ).isoformat()

        rem = database.apply_reminder_action(
            reminder_id, action=req.action, new_due_at=new_due_at
        )
        if not rem:
            raise HTTPException(status_code=404, detail="Reminder not found")

        followup_prompt = None
        if req.action in {"pass", "snooze"} and (
            rem["pass_count"] + rem["snooze_count"] >= 2
        ):
            followup_prompt = (
                f"لاحظت إن مهمة '{rem['title']}' اتأجلت أكتر من مرة. تحب نقسمها لخطوة صغيرة مدتها 10 دقايق أو نغير ميعادها لوقت أريح؟"
            )
            database.mark_reminder_followup_sent(reminder_id)

        return {"reminder": rem, "followup_suggestion": followup_prompt}

    @app.get("/users/{user_id}/reminders/followups")
    def pending_followups(user_id: str) -> dict[str, Any]:
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        reminders = database.list_reminders(user_id)
        needs_checkin = [
            r
            for r in reminders
            if r["status"] in {"snoozed", "passed"}
            and (r["snooze_count"] + r["pass_count"] >= 2)
        ]
        return {"followups": needs_checkin}

    # --- Emergency System ---
    @app.get("/users/{user_id}/emergency-contacts")
    def list_emergency_contacts(user_id: str) -> dict[str, Any]:
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"contacts": database.list_emergency_contacts(user_id)}

    @app.post("/emergency-contacts")
    def add_emergency_contact(req: EmergencyContactCreateRequest) -> dict[str, Any]:
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        contact = database.add_emergency_contact(
            user_id=req.user_id,
            contact_name=req.contact_name,
            phone_number=req.phone_number,
            relation=req.relation,
            priority=req.priority,
        )
        return {"contact": contact}

    @app.delete("/emergency-contacts/{contact_id}")
    def delete_emergency_contact(contact_id: str) -> dict[str, Any]:
        if not database.delete_emergency_contact(contact_id):
            raise HTTPException(status_code=404, detail="Contact not found")
        return {"deleted": True}

    @app.post("/sos/trigger")
    async def trigger_sos(req: SosTriggerRequest) -> dict[str, Any]:
        try:
            return await sos_service.trigger_sos(
                user_id=req.user_id,
                latitude=req.latitude,
                longitude=req.longitude,
                location_consent_confirmed=req.location_consent_confirmed,
                custom_message=req.custom_message,
            )
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        except PermissionError as exc:
            raise HTTPException(status_code=403, detail=str(exc)) from exc

    @app.get("/sos/nearest-hospitals")
    async def nearest_hospitals(
        latitude: float = Query(..., ge=-90.0, le=90.0),
        longitude: float = Query(..., ge=-180.0, le=180.0),
    ) -> dict[str, Any]:
        return await sos_service.find_nearest_hospitals(latitude, longitude)

    # --- Friend Radar & Shared Goals ---
    @app.post("/radar/presence")
    def update_radar_presence(req: RadarPresenceRequest) -> dict[str, Any]:
        try:
            presence = radar_service.update_presence(
                user_id=req.user_id,
                latitude=req.latitude,
                longitude=req.longitude,
                current_goal=req.current_goal,
                is_visible=req.is_visible,
            )
            return {"presence": presence}
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        except PermissionError as exc:
            raise HTTPException(status_code=403, detail=str(exc)) from exc

    @app.get("/radar/nearby")
    def get_nearby_users(
        user_id: str,
        latitude: float = Query(..., ge=-90.0, le=90.0),
        longitude: float = Query(..., ge=-180.0, le=180.0),
        radius_km: float = Query(default=5.0, ge=0.2, le=50.0),
    ) -> dict[str, Any]:
        try:
            users = radar_service.discover_nearby(
                user_id=user_id,
                latitude=latitude,
                longitude=longitude,
                radius_km=radius_km,
            )
            return {"nearby_users": users}
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        except PermissionError as exc:
            raise HTTPException(status_code=403, detail=str(exc)) from exc

    @app.post("/friends/request")
    def send_friend_request(req: FriendRequestCreate) -> dict[str, Any]:
        if req.requester_id == req.addressee_id:
            raise HTTPException(status_code=400, detail="Cannot add yourself as a friend")
        if not database.get_user(req.requester_id) or not database.get_user(
            req.addressee_id
        ):
            raise HTTPException(status_code=404, detail="User not found")
        return {"friendship": database.create_friend_request(req.requester_id, req.addressee_id)}

    @app.get("/users/{user_id}/friends")
    def list_friends(user_id: str) -> dict[str, Any]:
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"friendships": database.list_friendships(user_id)}

    @app.post("/friends/{friendship_id}/respond")
    def respond_friend(friendship_id: str, req: FriendRequestRespond) -> dict[str, Any]:
        try:
            updated = database.respond_friend_request(
                friendship_id, req.user_id, req.decision
            )
        except PermissionError as exc:
            raise HTTPException(status_code=403, detail=str(exc)) from exc
        if not updated:
            raise HTTPException(status_code=404, detail="Friend request not found")
        return {"friendship": updated}

    @app.patch("/friends/{friendship_id}/location-sharing")
    def update_friend_location(
        friendship_id: str, req: FriendLocationShareUpdate
    ) -> dict[str, Any]:
        expires_at = (
            RadarService.compute_expiry_iso(req.duration_minutes)
            if req.share_exact_location
            else None
        )
        try:
            updated = database.update_friend_location_sharing(
                friendship_id, req.user_id, req.share_exact_location, expires_at
            )
        except PermissionError as exc:
            raise HTTPException(status_code=403, detail=str(exc)) from exc
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        if not updated:
            raise HTTPException(status_code=404, detail="Friendship not found")
        return {"friendship": updated}

    @app.post("/goals")
    def create_goal(req: SharedGoalCreateRequest) -> dict[str, Any]:
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"goal": database.add_shared_goal(req.user_id, req.title, req.category)}

    @app.get("/users/{user_id}/goals")
    def list_goals(user_id: str) -> dict[str, Any]:
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"goals": database.list_shared_goals(user_id)}

    # Serve bundled Flutter Web frontend at / when static_web/ exists (single-Space deploy)
    static_web_dir = Path(__file__).resolve().parent.parent / "static_web"
    if static_web_dir.exists() and (static_web_dir / "index.html").exists():
        app.mount(
            "/",
            StaticFiles(directory=str(static_web_dir), html=True),
            name="flutter_web",
        )

    return app


app = create_app()
