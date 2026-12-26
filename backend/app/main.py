"""FastAPI application for Virtual Mum backend."""

import base64
from collections import deque
from datetime import datetime, timedelta, timezone
import hmac
import json
import os
from pathlib import Path
import sys
import time
from typing import Any
from urllib.parse import quote_plus, urlencode

# Allow running cleanly with local .deps folder on systems where venv shims are restricted
_DEPS_DIR = Path(__file__).resolve().parent.parent / ".deps"
if _DEPS_DIR.exists() and str(_DEPS_DIR) not in sys.path:
    sys.path.insert(0, str(_DEPS_DIR))

from fastapi import (
    BackgroundTasks,
    FastAPI,
    File,
    Form,
    HTTPException,
    Query,
    Request,
    UploadFile,
)
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import (
    HTMLResponse,
    JSONResponse,
    RedirectResponse,
    Response,
    StreamingResponse,
)
from fastapi.staticfiles import StaticFiles

from .config import Settings, get_settings
from .database import (
    Database,
    compute_next_occurrence_iso,
    describe_recurrence_ar,
    normalize_recurrence_rule,
)
from .gemini_service import (
    AIClientProtocol,
    GeminiAIClient,
    GeminiNotConfiguredError,
)
from .models import (
    AzkarTapRequest,
    ChatRequest,
    ChatResponse,
    ChatThreadCreateRequest,
    ChatThreadRenameRequest,
    ContactMessageRequest,
    DailyClosureSaveRequest,
    DailyPlanRolloverRequest,
    DailyPlanSaveRequest,
    DailyPlanToggleRequest,
    EmailNotificationSettingsRequest,
    EmergencyContactCreateRequest,
    FocusSessionActionRequest,
    FocusSessionCreateRequest,
    FriendLocationShareUpdate,
    FriendRequestCreate,
    FriendRequestRespond,
    FunnelEventRequest,
    GoogleTokenExchangeRequest,
    HabitCheckinRequest,
    HabitCreateRequest,
    HelpStartRequest,
    MemoryCreateRequest,
    MemoryUpdateRequest,
    MoodLogCreateRequest,
    PersonaBaselineUpdateRequest,
    PrayerSettingsUpdateRequest,
    PushSubscribeRequest,
    RadarBlockRequest,
    RadarPresenceRequest,
    RadarReportRequest,
    RecurringReminderCreateRequest,
    RecurringSeriesPatchRequest,
    ReminderActionRequest,
    ReminderCreateRequest,
    ReminderUpdateRequest,
    SharedGoalCreateRequest,
    SosTriggerRequest,
    TaskBreakdownSuggestRequest,
    TaskStepsSaveRequest,
    TtsSynthesizeRequest,
    UserCreateRequest,
    UserPreferencesUpdateRequest,
    UserUpdateConsentRequest,
)
from .safety import sanitize_memory_content
from .services.chat_service import ChatService
from .services.email_service import EmailService, is_valid_email
from .services.prayer_service import get_prayer_schedule_for_user
from .services.google_auth_service import (
    GoogleOAuthClientProtocol,
    HttpxGoogleOAuthClient,
    sanitize_app_origin,
    sign_payload,
    verify_payload,
)
from .services.legal_pages import (
    render_contact_html,
    render_privacy_policy_html,
    render_terms_html,
)
from .services.radar_service import RadarService
from .services.sos_service import SosService
from .services.web_push_service import WebPushService, generate_vapid_keypair


def _request_origin(request: Request) -> str:
    """Resolve external origin cleanly behind Vercel HTTPS reverse proxies."""
    proto = (
        (request.headers.get("x-forwarded-proto") or request.url.scheme or "http")
        .split(",")[0]
        .strip()
    )
    host = (
        (
            request.headers.get("x-forwarded-host")
            or request.headers.get("host")
            or request.url.netloc
        )
        .split(",")[0]
        .strip()
    )
    if host and not host.startswith(("localhost", "127.0.0.1")) and proto == "http":
        proto = "https"
    return f"{proto}://{host}".rstrip("/")


def create_app(
    *,
    db: Database | None = None,
    ai_client: AIClientProtocol | None = None,
    settings: Settings | None = None,
    email_service: EmailService | None = None,
    google_oauth_client: GoogleOAuthClientProtocol | None = None,
    push_service: WebPushService | None = None,
) -> FastAPI:
    """Build and configure the FastAPI instance."""
    cfg = settings or get_settings()
    database = db or Database(
        cfg.effective_sqlite_path, database_url=cfg.effective_database_url
    )
    email_svc = email_service or EmailService(cfg)
    oauth_client: GoogleOAuthClientProtocol = (
        google_oauth_client or HttpxGoogleOAuthClient()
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

    rate_buckets: dict[str, deque[float]] = {}

    @app.middleware("http")
    async def _rate_limit_middleware(request: Request, call_next: Any) -> Any:
        if (
            cfg.rate_limit_enabled
            and request.method == "POST"
            and request.url.path in {"/chat", "/chat/stream", "/chat/multipart"}
        ):
            client_ip = (
                (request.headers.get("x-forwarded-for") or "").split(",")[0].strip()
                or (request.client.host if request.client else "unknown")
            )
            now_ts = time.monotonic()
            bucket = rate_buckets.setdefault(client_ip, deque())
            while bucket and now_ts - bucket[0] > 60.0:
                bucket.popleft()
            if len(bucket) >= cfg.rate_limit_rpm:
                return JSONResponse(
                    status_code=429,
                    content={
                        "detail": "تم إرسال رسائل كثيرة بسرعة، انتظر لحظات ثم أعد المحاولة."
                    },
                )
            bucket.append(now_ts)
        return await call_next(request)

    cached_gemini_client: AIClientProtocol | None = None
    cached_push_svc: WebPushService | None = push_service

    def _log_ai_event(
        event_type: str, model_name: str, used_fallback: bool, latency_ms: int
    ) -> None:
        database.log_api_event(
            event_type=event_type,
            model_name=model_name,
            used_fallback=used_fallback,
            latency_ms=latency_ms,
        )

    def _get_ai_client() -> AIClientProtocol:
        nonlocal cached_gemini_client
        if ai_client is not None:
            return ai_client
        if cached_gemini_client is None:
            cached_gemini_client = GeminiAIClient(cfg, event_logger=_log_ai_event)
        return cached_gemini_client

    def _get_push_service() -> WebPushService:
        nonlocal cached_push_svc
        if cached_push_svc is not None:
            return cached_push_svc
        priv = cfg.effective_vapid_private_key or database.get_setting("vapid_private_key") or ""
        pub = cfg.effective_vapid_public_key or database.get_setting("vapid_public_key") or ""
        if not priv or not pub:
            priv, pub = generate_vapid_keypair()
            database.set_setting("vapid_private_key", priv)
            database.set_setting("vapid_public_key", pub)
        cached_push_svc = WebPushService(
            private_key_b64=priv,
            public_key_b64=pub,
            subject=cfg.vapid_subject,
        )
        return cached_push_svc

    def _issue_session_token(user_id: str) -> str:
        return sign_payload(
            {"uid": user_id, "type": "session"},
            cfg.effective_oauth_secret,
            ttl_seconds=60 * 60 * 24 * 30,
        )

    def _require_auth_user(
        request: Request, target_user_id: str | None = None
    ) -> str:
        if not cfg.require_user_auth:
            return target_user_id or ""
        auth_header = (request.headers.get("authorization") or "").strip()
        if not auth_header.lower().startswith("bearer "):
            raise HTTPException(
                status_code=401, detail="يرجى تسجيل الدخول لإتمام هذا الإجراء."
            )
        token = auth_header[7:].strip()
        payload = verify_payload(token, cfg.effective_oauth_secret)
        if not payload or payload.get("type") != "session" or not payload.get("uid"):
            raise HTTPException(
                status_code=401, detail="انتهت صلاحية الجلسة، يرجى تسجيل الدخول مجدداً."
            )
        uid = str(payload["uid"])
        if target_user_id is not None and uid != target_user_id:
            raise HTTPException(
                status_code=403, detail="غير مصرح بالوصول إلى بيانات حساب آخر."
            )
        return uid

    def _require_admin(request: Request) -> None:
        expected = cfg.effective_admin_api_key
        supplied = (request.headers.get("x-admin-key") or "").strip()
        if not expected or not supplied or not hmac.compare_digest(supplied, expected):
            raise HTTPException(status_code=403, detail="Admin access required.")

    @app.get("/health")
    def health() -> dict[str, Any]:
        return {
            "status": "ok",
            "database_backend": database.backend_name,
            "gemini_configured": bool(
                cfg.gemini_api_key or os.getenv("GEMINI_API_KEY", "")
            ),
            "google_oauth_configured": cfg.google_oauth_configured,
            "gmail_smtp_configured": cfg.gmail_smtp_configured,
            "web_push_enabled": True,
        }

    # --- Legal, Privacy, Terms & Contact ---
    @app.get("/privacy", response_class=HTMLResponse)
    def privacy_policy_page() -> HTMLResponse:
        return HTMLResponse(content=render_privacy_policy_html())

    @app.get("/terms", response_class=HTMLResponse)
    def terms_of_service_page() -> HTMLResponse:
        return HTMLResponse(content=render_terms_html())

    @app.get("/contact", response_class=HTMLResponse)
    def contact_page() -> HTMLResponse:
        return HTMLResponse(content=render_contact_html())

    @app.post("/contact")
    def submit_contact_message(
        req: ContactMessageRequest, request: Request
    ) -> dict[str, Any]:
        if req.user_id:
            _require_auth_user(request, req.user_id)
        if req.email and req.email.strip() and not is_valid_email(req.email):
            raise HTTPException(status_code=422, detail="صيغة البريد الإلكتروني غير صحيحة.")
        msg = database.add_contact_message(
            name=req.name.strip(),
            email=req.email.strip() if req.email else None,
            category=req.category,
            message=req.message.strip(),
            user_id=req.user_id,
        )
        return {"received": True, "ticket_id": msg["id"]}

    # --- Google OAuth & Account Sync ---
    @app.get("/auth/config")
    def auth_config() -> dict[str, Any]:
        return {
            "google_oauth_configured": cfg.google_oauth_configured,
            "gmail_smtp_configured": cfg.gmail_smtp_configured,
        }

    @app.get("/auth/google/login")
    def google_login(
        request: Request,
        link_user_id: str | None = Query(default=None),
        locale: str = Query(default="ar_eg"),
        baseline_role: str = Query(default="warm_companion"),
        user_gender: str = Query(default="unspecified"),
        age: int | None = Query(default=None, ge=13, le=120),
        voice_gender: str = Query(default="female"),
        terms_accepted: bool = Query(default=False),
        redirect_origin: str | None = Query(default=None),
    ) -> RedirectResponse:
        origin = _request_origin(request)
        app_origin = sanitize_app_origin(redirect_origin, origin, cfg)
        if not cfg.google_oauth_configured:
            if "application/json" in (request.headers.get("accept") or ""):
                raise HTTPException(
                    status_code=503,
                    detail="GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET are not configured yet.",
                )
            return RedirectResponse(
                url=f"{app_origin}/app/?auth_error=google_oauth_not_configured",
                status_code=302,
            )

        redirect_uri = cfg.effective_google_redirect_uri or f"{origin}/auth/google/callback"
        valid_role = (
            baseline_role
            if baseline_role
            in {"warm_companion", "encouraging_friend", "calm_organizer", "roasting_mum"}
            else "warm_companion"
        )
        valid_user_gender = (
            user_gender if user_gender in {"male", "female", "unspecified"} else "unspecified"
        )
        valid_voice_gender = voice_gender if voice_gender in {"male", "female"} else "female"
        state = sign_payload(
            {
                "link_user_id": link_user_id,
                "locale": locale[:20],
                "baseline_role": valid_role,
                "user_gender": valid_user_gender,
                "age": age,
                "voice_gender": valid_voice_gender,
                "terms_accepted": terms_accepted,
                "app_origin": app_origin,
                "redirect_uri": redirect_uri,
            },
            cfg.effective_oauth_secret,
            ttl_seconds=900,
        )
        query = urlencode(
            {
                "client_id": cfg.effective_google_client_id,
                "redirect_uri": redirect_uri,
                "response_type": "code",
                "scope": "openid email profile",
                "access_type": "offline",
                "prompt": "select_account",
                "state": state,
            }
        )
        return RedirectResponse(
            url=f"https://accounts.google.com/o/oauth2/v2/auth?{query}",
            status_code=302,
        )

    @app.get("/auth/google/callback")
    def google_callback(
        request: Request,
        code: str | None = Query(default=None),
        state: str | None = Query(default=None),
        error: str | None = Query(default=None),
    ) -> RedirectResponse:
        origin = _request_origin(request)
        state_data = (
            verify_payload(state, cfg.effective_oauth_secret) if state else None
        )
        app_origin = sanitize_app_origin(
            (state_data or {}).get("app_origin"), origin, cfg
        )
        if error:
            return RedirectResponse(
                url=f"{app_origin}/app/?auth_error={quote_plus(error)}", status_code=302
            )
        if not code or not state_data:
            return RedirectResponse(
                url=f"{app_origin}/app/?auth_error=invalid_oauth_state", status_code=302
            )
        try:
            profile = oauth_client.fetch_user_profile(
                code=code,
                redirect_uri=str(state_data["redirect_uri"]),
                client_id=cfg.effective_google_client_id,
                client_secret=cfg.effective_google_client_secret,
            )
            google_sub = str(profile.get("sub") or "").strip()
            email = str(profile.get("email") or "").strip().lower()
            email_verified = profile.get("email_verified", True)
            if not google_sub or not email or email_verified is False:
                raise ValueError("Verified Google email/sub not present.")
            user = database.upsert_google_user(
                google_sub=google_sub,
                email=email,
                display_name=str(profile.get("name") or email.split("@")[0]),
                avatar_url=profile.get("picture"),
                locale=str(state_data.get("locale") or "ar_eg"),
                baseline_role=str(state_data.get("baseline_role") or "warm_companion"),
                link_user_id=state_data.get("link_user_id"),
                user_gender=str(state_data.get("user_gender") or "unspecified"),
                age=state_data.get("age"),
                voice_gender=str(state_data.get("voice_gender") or "female"),
                terms_accepted=bool(state_data.get("terms_accepted", False)),
            )
            token = sign_payload(
                {"user_id": user["id"]}, cfg.effective_oauth_secret, ttl_seconds=300
            )
            return RedirectResponse(
                url=f"{app_origin}/app/?google_token={quote_plus(token)}", status_code=302
            )
        except Exception:
            return RedirectResponse(
                url=f"{app_origin}/app/?auth_error=google_exchange_failed", status_code=302
            )

    @app.post("/auth/google/exchange")
    def exchange_google_token(req: GoogleTokenExchangeRequest) -> dict[str, Any]:
        payload = verify_payload(req.token, cfg.effective_oauth_secret)
        if not payload or not payload.get("user_id"):
            raise HTTPException(
                status_code=401, detail="Invalid or expired Google sign-in token."
            )
        user = database.get_user(str(payload["user_id"]))
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        return {
            "user": user,
            "persona": database.get_persona(user["id"]),
            "access_token": _issue_session_token(user["id"]),
        }

    # --- Users & Onboarding ---
    @app.post("/users")
    def create_user(req: UserCreateRequest) -> dict[str, Any]:
        if not req.terms_accepted:
            raise HTTPException(
                status_code=422,
                detail="يجب الموافقة على شروط الاستخدام وسياسة الخصوصية أولاً.",
            )
        if req.email and not is_valid_email(req.email):
            raise HTTPException(status_code=422, detail="Invalid email format.")
        if req.notification_email and not is_valid_email(req.notification_email):
            raise HTTPException(
                status_code=422, detail="Invalid notification_email format."
            )
        user = database.create_user(
            display_name=req.display_name,
            locale=req.locale,
            baseline_role=req.baseline_role,
            radar_opt_in=req.radar_opt_in,
            incognito_default=req.incognito_default,
            location_consent=req.location_consent,
            email=req.email,
            notification_email=req.notification_email,
            email_notifications=req.email_notifications,
            age_verified_18=req.age_verified_18,
            radar_night_hide=req.radar_night_hide,
            timezone_offset_minutes=req.timezone_offset_minutes,
            user_gender=req.user_gender,
            age=req.age,
            voice_gender=req.voice_gender,
            guardian_consent=req.guardian_consent,
            terms_accepted=req.terms_accepted,
        )
        persona = database.get_persona(user["id"])
        return {
            "user": user,
            "persona": persona,
            "access_token": _issue_session_token(user["id"]),
        }

    @app.get("/users")
    def list_users(request: Request) -> dict[str, Any]:
        _require_admin(request)
        return {"users": database.list_users()}

    @app.get("/users/{user_id}")
    def get_user(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        user = database.get_user(user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        return {"user": user, "persona": database.get_persona(user_id)}

    @app.get("/users/{user_id}/export")
    def export_user_data(user_id: str, request: Request) -> Response:
        _require_auth_user(request, user_id)
        bundle = database.export_user_data(user_id)
        if not bundle:
            raise HTTPException(status_code=404, detail="User not found")
        payload = json.dumps(bundle, ensure_ascii=False, indent=2)
        return Response(
            content=payload,
            media_type="application/json; charset=utf-8",
            headers={
                "Content-Disposition": 'attachment; filename="virtual_mum_export.json"'
            },
        )

    @app.delete("/users/{user_id}")
    def delete_user_account(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.delete_user_account(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"deleted": True}

    @app.patch("/users/{user_id}/consent")
    def update_consents(
        user_id: str, req: UserUpdateConsentRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        updated = database.update_user_consents(
            user_id,
            radar_opt_in=req.radar_opt_in,
            incognito_default=req.incognito_default,
            location_consent=req.location_consent,
            age_verified_18=req.age_verified_18,
            radar_night_hide=req.radar_night_hide,
            timezone_offset_minutes=req.timezone_offset_minutes,
            user_gender=req.user_gender,
            age=req.age,
            voice_gender=req.voice_gender,
            guardian_consent=req.guardian_consent,
            terms_accepted=req.terms_accepted,
        )
        if not updated:
            raise HTTPException(status_code=404, detail="User not found")
        return {"user": updated}

    @app.patch("/users/{user_id}/preferences")
    def update_preferences(
        user_id: str, req: UserPreferencesUpdateRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        updated = database.update_user_preferences(
            user_id,
            user_gender=req.user_gender,
            voice_gender=req.voice_gender,
            response_length_pref=req.response_length_pref,
            allow_nicknames=req.allow_nicknames,
            preferred_focus_windows=req.preferred_focus_windows,
            clear_focus_windows=req.clear_focus_windows,
            proactive_followup_enabled=req.proactive_followup_enabled,
            followup_daily_limit=req.followup_daily_limit,
            quiet_hours_start=req.quiet_hours_start,
            quiet_hours_end=req.quiet_hours_end,
            clear_quiet_hours=req.clear_quiet_hours,
            work_days=req.work_days,
            clear_work_days=req.clear_work_days,
            weekly_review_enabled=req.weekly_review_enabled,
        )
        if not updated:
            raise HTTPException(status_code=404, detail="User not found")
        return {"user": updated}

    @app.patch("/users/{user_id}/email-settings")
    def update_email_settings(
        user_id: str, req: EmailNotificationSettingsRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if req.notification_email is not None and req.notification_email.strip():
            if not is_valid_email(req.notification_email):
                raise HTTPException(status_code=422, detail="صيغة البريد الإلكتروني غير صحيحة.")
        updated = database.update_email_settings(
            user_id,
            notification_email=req.notification_email,
            email_notifications=req.email_notifications,
        )
        if not updated:
            raise HTTPException(status_code=404, detail="User not found")
        return {
            "user": updated,
            "gmail_smtp_configured": cfg.gmail_smtp_configured,
        }

    @app.post("/users/{user_id}/email-test")
    def send_test_email(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        user = database.get_user(user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        res = email_svc.send_test_email(user=user, app_url=_request_origin(request))
        if res["reason"] == "missing_or_invalid_recipient":
            raise HTTPException(
                status_code=400, detail="يرجى إدخال بريد Gmail صحيح أولاً."
            )
        return res

    # --- Adaptive Personality ---
    @app.get("/users/{user_id}/persona")
    def get_persona(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        persona = database.get_persona(user_id)
        if not persona:
            raise HTTPException(status_code=404, detail="Persona not found")
        return persona

    @app.post("/users/{user_id}/persona/reset")
    def reset_persona(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        persona = database.reset_persona(user_id)
        if not persona:
            raise HTTPException(status_code=404, detail="User not found")
        return persona

    @app.patch("/users/{user_id}/persona/baseline")
    def update_persona_baseline(
        user_id: str, req: PersonaBaselineUpdateRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        persona = database.set_baseline_role(user_id, req.baseline_role)
        if not persona:
            raise HTTPException(status_code=404, detail="User not found")
        return {"user": database.get_user(user_id), "persona": persona}

    # --- AI Chat (JSON + SSE Streaming + Multipart Multimodal) ---
    @app.post("/chat", response_model=ChatResponse)
    def chat(
        req: ChatRequest, background_tasks: BackgroundTasks, request: Request
    ) -> ChatResponse:
        _require_auth_user(request, req.user_id)
        try:
            service = ChatService(
                database,
                _get_ai_client(),
                email_service=email_svc,
                app_url=cfg.public_app_url or "https://virtual-mum.vercel.app",
            )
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

    @app.post("/chat/stream")
    def chat_stream(req: ChatRequest, request: Request) -> StreamingResponse:
        _require_auth_user(request, req.user_id)
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found.")
        service = ChatService(
            database,
            _get_ai_client(),
            email_service=email_svc,
            app_url=cfg.public_app_url or "https://virtual-mum.vercel.app",
        )

        def _event_generator():
            try:
                for event in service.handle_chat_stream(req):
                    yield f"data: {json.dumps(event, ensure_ascii=False)}\n\n"
            except Exception as exc:
                err_payload = {"type": "error", "detail": str(exc)}
                yield f"data: {json.dumps(err_payload, ensure_ascii=False)}\n\n"

        return StreamingResponse(
            _event_generator(),
            media_type="text/event-stream",
            headers={
                "Cache-Control": "no-cache",
                "X-Accel-Buffering": "no",
            },
        )

    @app.post("/chat/multipart", response_model=ChatResponse)
    async def chat_multipart(
        request: Request,
        background_tasks: BackgroundTasks,
        user_id: str = Form(...),
        message: str = Form(""),
        thread_id: str | None = Form(None),
        is_incognito: bool | None = Form(None),
        client_timezone_iso: str | None = Form(None),
        image: UploadFile | None = File(None),
        audio: UploadFile | None = File(None),
    ) -> ChatResponse:
        _require_auth_user(request, user_id)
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
            thread_id=thread_id,
            is_incognito=is_incognito,
            image_base64=img_b64,
            image_mime_type=img_mime,
            audio_base64=aud_b64,
            audio_mime_type=aud_mime,
            client_timezone_iso=client_timezone_iso,
        )
        return chat(req, background_tasks, request)

    @app.get("/users/{user_id}/chat-threads")
    def get_chat_threads(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"threads": database.list_chat_threads(user_id)}

    @app.post("/chat/threads")
    def create_chat_thread_endpoint(
        req: ChatThreadCreateRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        thread = database.create_chat_thread(
            req.user_id, title=(req.title or "").strip() or "محادثة جديدة"
        )
        return {"thread": thread}

    @app.patch("/chat/threads/{thread_id}")
    def rename_chat_thread_endpoint(
        thread_id: str, req: ChatThreadRenameRequest, request: Request
    ) -> dict[str, Any]:
        existing = database.get_chat_thread(thread_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Thread not found")
        _require_auth_user(request, existing["user_id"])
        updated = database.update_chat_thread(thread_id, title=req.title)
        if not updated:
            raise HTTPException(status_code=404, detail="Thread not found")
        return {"thread": updated}

    @app.delete("/chat/threads/{thread_id}")
    def delete_chat_thread_endpoint(
        thread_id: str, request: Request
    ) -> dict[str, Any]:
        existing = database.get_chat_thread(thread_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Thread not found")
        _require_auth_user(request, existing["user_id"])
        if not database.delete_chat_thread(thread_id):
            raise HTTPException(status_code=404, detail="Thread not found")
        return {"deleted": True}

    @app.get("/users/{user_id}/messages")
    def get_messages(
        user_id: str,
        request: Request,
        limit: int = Query(default=30, ge=1, le=200),
        thread_id: str | None = Query(default=None),
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {
            "messages": database.list_recent_messages(
                user_id,
                limit=limit,
                include_incognito=True,
                thread_id=thread_id,
            )
        }

    @app.delete("/users/{user_id}/messages")
    def clear_messages(
        user_id: str,
        request: Request,
        thread_id: str | None = Query(default=None),
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        count = database.clear_messages(user_id, thread_id=thread_id)
        return {"deleted_count": count}

    # --- Memory Vault ---
    @app.get("/users/{user_id}/memories")
    def list_memories(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"memories": database.list_memories(user_id)}

    @app.post("/memories")
    def create_memory(req: MemoryCreateRequest, request: Request) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        clean_content, rejected = sanitize_memory_content(req.content)
        if rejected or not clean_content:
            raise HTTPException(
                status_code=400,
                detail="تم رفض المحتوى لاحتوائه على أوامر غير مسموح بحفظها في الذاكرة.",
            )
        mem = database.add_memory(
            user_id=req.user_id,
            category=req.category,
            content=clean_content,
            importance=req.importance,
            embedding=None,
            user_verified=req.user_verified,
        )
        return {"memory": mem}

    @app.patch("/memories/{memory_id}")
    def update_memory(
        memory_id: str, req: MemoryUpdateRequest, request: Request
    ) -> dict[str, Any]:
        existing = database.get_memory(memory_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Memory not found")
        _require_auth_user(request, existing["user_id"])
        mem = database.update_memory(
            memory_id,
            category=req.category,
            content=req.content,
            importance=req.importance,
            embedding=None,
            user_verified=req.user_verified,
        )
        if not mem:
            raise HTTPException(status_code=404, detail="Memory not found")
        return {"memory": mem}

    @app.delete("/memories/{memory_id}")
    def delete_memory(memory_id: str, request: Request) -> dict[str, Any]:
        existing = database.get_memory(memory_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Memory not found")
        _require_auth_user(request, existing["user_id"])
        if not database.delete_memory(memory_id):
            raise HTTPException(status_code=404, detail="Memory not found")
        return {"deleted": True}

    @app.delete("/users/{user_id}/memories")
    def clear_memories(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        count = database.clear_memories(user_id)
        return {"deleted_count": count}

    # --- Smart Reminders (Done / Pass / Snooze + Gentle Follow-up) ---
    @app.get("/users/{user_id}/reminders")
    def list_reminders(
        user_id: str, request: Request, status: str | None = Query(default=None)
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"reminders": database.list_reminders(user_id, status=status)}

    @app.post("/reminders")
    def create_reminder(req: ReminderCreateRequest, request: Request) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        user = database.get_user(req.user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        idem_key = f"rem:{req.client_request_id.strip()}" if req.client_request_id and req.client_request_id.strip() else None
        if idem_key:
            cached = database.get_idempotent_chat_response(req.user_id, idem_key)
            if cached is not None and isinstance(cached.get("reminder"), dict):
                return {**cached, "deduplicated": True}
        dup = database.find_duplicate_pending_reminder(req.user_id, req.title, req.due_at)
        if dup is not None:
            payload = {"reminder": dup, "email_notification": None, "deduplicated": True}
            if idem_key:
                database.save_idempotent_chat_response(req.user_id, idem_key, payload)
            return payload
        rem = database.create_reminder(
            user_id=req.user_id,
            title=req.title,
            due_at=req.due_at,
            notes=req.notes,
        )
        email_res: dict[str, Any] | None = None
        if user.get("email_notifications"):
            email_res = email_svc.send_reminder_email(
                user=user,
                reminder=rem,
                app_url=_request_origin(request),
                is_manual_nudge=False,
            )
            if email_res.get("sent"):
                rem = database.mark_reminder_email_sent(rem["id"]) or rem
        payload = {"reminder": rem, "email_notification": email_res, "deduplicated": False}
        if idem_key:
            database.save_idempotent_chat_response(req.user_id, idem_key, payload)
        return payload

    @app.patch("/reminders/{reminder_id}")
    def update_reminder(
        reminder_id: str, req: ReminderUpdateRequest, request: Request
    ) -> dict[str, Any]:
        existing = database.get_reminder(reminder_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Reminder not found")
        _require_auth_user(request, existing["user_id"])
        updated = database.update_reminder(
            reminder_id,
            title=req.title,
            due_at=req.due_at,
            notes=req.notes,
        )
        if not updated:
            raise HTTPException(status_code=404, detail="Reminder not found")
        return {"reminder": updated}

    @app.patch("/reminders/{reminder_id}/steps")
    def update_reminder_steps(
        reminder_id: str, req: TaskStepsSaveRequest, request: Request
    ) -> dict[str, Any]:
        existing = database.get_reminder(reminder_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Reminder not found")
        _require_auth_user(request, existing["user_id"])
        updated = database.update_reminder_steps(
            existing["user_id"],
            reminder_id,
            [s.model_dump() for s in req.steps],
        )
        if not updated:
            raise HTTPException(status_code=404, detail="Reminder not found")
        steps_list = updated.get("steps") or []
        all_done = bool(steps_list) and all(bool(s.get("is_done")) for s in steps_list)
        return {"reminder": updated, "all_steps_done": all_done}

    @app.delete("/reminders/{reminder_id}")
    def delete_reminder(reminder_id: str, request: Request) -> dict[str, Any]:
        existing = database.get_reminder(reminder_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Reminder not found")
        _require_auth_user(request, existing["user_id"])
        if not database.delete_reminder(reminder_id):
            raise HTTPException(status_code=404, detail="Reminder not found")
        return {"deleted": True}

    @app.post("/reminders/{reminder_id}/send-email")
    def send_reminder_email_now(reminder_id: str, request: Request) -> dict[str, Any]:
        rem = database.get_reminder(reminder_id)
        if not rem:
            raise HTTPException(status_code=404, detail="Reminder not found")
        _require_auth_user(request, rem["user_id"])
        user = database.get_user(rem["user_id"])
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        res = email_svc.send_reminder_email(
            user=user,
            reminder=rem,
            app_url=_request_origin(request),
            is_manual_nudge=True,
        )
        if res["reason"] == "missing_or_invalid_recipient":
            raise HTTPException(
                status_code=400,
                detail="أضف بريد Gmail الخاص بك في إعدادات الإشعارات أولاً.",
            )
        if res.get("sent"):
            rem = database.mark_reminder_email_sent(rem["id"]) or rem
        return {"reminder": rem, "email_notification": res}

    @app.post("/reminders/{reminder_id}/action")
    def reminder_action(
        reminder_id: str, req: ReminderActionRequest, request: Request
    ) -> dict[str, Any]:
        existing = database.get_reminder(reminder_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Reminder not found")
        _require_auth_user(request, existing["user_id"])
        new_due_at = None
        if req.action == "snooze":
            if req.custom_due_at_iso:
                try:
                    parsed = datetime.fromisoformat(
                        req.custom_due_at_iso.strip().replace("Z", "+00:00")
                    )
                    if parsed.tzinfo is None:
                        u_tz = database.get_user(existing["user_id"])
                        offset = int(u_tz.get("timezone_offset_minutes", 120)) if u_tz else 120
                        parsed = parsed.replace(tzinfo=timezone(timedelta(minutes=offset)))
                    new_due_at = parsed.isoformat()
                except Exception as exc:
                    raise HTTPException(
                        status_code=422, detail=f"صيغة الموعد غير صالحة: {exc}"
                    ) from exc
            else:
                new_due_at = (
                    datetime.now(timezone.utc) + timedelta(minutes=req.snooze_minutes)
                ).isoformat()

        rem = database.apply_reminder_action(
            reminder_id, action=req.action, new_due_at=new_due_at
        )
        if not rem:
            raise HTTPException(status_code=404, detail="Reminder not found")

        user = database.get_user(existing["user_id"])
        has_push = bool(database.list_push_subscriptions(existing["user_id"]))
        has_email = bool(
            user
            and user.get("email_notifications")
            and (user.get("notification_email") or user.get("email"))
        )
        notif_ready = (
            bool(req.notifications_ready or has_email)
            if req.notifications_ready is not None
            else (has_push or has_email)
        )
        notification_note = None
        if req.action == "snooze":
            notification_note = (
                "تم تأجيل نفس التذكير لموعده الجديد."
                if notif_ready
                else "تم حفظ التأجيل. فعّل الإشعارات عشان يوصلك التنبيه في الموعد الجديد."
            )

        followup_prompt = None
        if req.action in {"pass", "snooze"} and (
            rem["pass_count"] + rem["snooze_count"] >= 2
        ):
            followup_prompt = (
                f"لاحظت إن مهمة '{rem['title']}' اتأجلت أكتر من مرة. تحب نصغّرها لخطوة 5 دقايق أو نبدأ جلسة تركيز قصيرة؟"
            )
            database.mark_reminder_followup_sent(reminder_id)

        next_occurrence = None
        if req.action == "done" and rem.get("recurrence_series_id") and not rem.get("recurrence_paused"):
            next_occurrence = database.get_series_next_pending(
                existing["user_id"],
                str(rem["recurrence_series_id"]),
                exclude_id=rem["id"],
            )

        return {
            "reminder": rem,
            "next_occurrence": next_occurrence,
            "followup_suggestion": followup_prompt,
            "notification_note": notification_note,
            "notifications_ready": notif_ready,
        }

    @app.post("/reminders/recurring")
    def create_recurring_reminder(
        req: RecurringReminderCreateRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        user = database.get_user(req.user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        offset = (
            req.timezone_offset_minutes
            if req.timezone_offset_minutes is not None
            else int(user.get("timezone_offset_minutes", 120) or 120)
        )
        rule, err_code = normalize_recurrence_rule(
            {
                "freq": req.freq,
                "days": req.days,
                "time_hhmm": req.time_hhmm,
                "tz_name": req.tz_name,
                "tz_offset_minutes": offset,
            },
            user_work_days=user.get("work_days"),
            default_offset_minutes=offset,
        )
        if err_code == "missing_work_days":
            raise HTTPException(
                status_code=400,
                detail="حدد أيام الشغل الأول قبل ضبط تذكير لأيام الشغل.",
            )
        if err_code or rule is None:
            raise HTTPException(
                status_code=422, detail=f"قاعدة التكرار غير صالحة ({err_code})."
            )
        next_due = compute_next_occurrence_iso(
            rule, after_utc=datetime.now(timezone.utc), fallback_offset_minutes=offset
        )
        dup = database.find_duplicate_pending_reminder(
            req.user_id, req.title, next_due
        )
        if dup is not None:
            return {
                "reminder": dup,
                "deduplicated": True,
                "recurrence_description": describe_recurrence_ar(rule),
            }
        rem = database.create_reminder(
            user_id=req.user_id,
            title=req.title,
            due_at=next_due,
            notes=req.notes,
            recurrence_rule=rule,
        )
        has_push = bool(database.list_push_subscriptions(req.user_id))
        has_email = bool(
            user.get("email_notifications")
            and (user.get("notification_email") or user.get("email"))
        )
        notif_ready = has_push or has_email
        return {
            "reminder": rem,
            "deduplicated": False,
            "recurrence_description": describe_recurrence_ar(rule),
            "notifications_ready": notif_ready,
            "limitation_note": (
                None
                if notif_ready
                else "تم حفظ القاعدة المتكررة، وفعّل الإشعارات لاستلام التنبيهات في وقتها. ملاحظة: تحديث الحلقات المستقبلية يعتمد على فتح التطبيق أو دورة الخادم اليومية."
            ),
        }

    @app.patch("/reminders/{reminder_id}/series")
    def patch_recurring_series(
        reminder_id: str, req: RecurringSeriesPatchRequest, request: Request
    ) -> dict[str, Any]:
        existing = database.get_reminder(reminder_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Reminder not found")
        _require_auth_user(request, existing["user_id"])
        user = database.get_user(existing["user_id"]) or {}
        next_rule = None
        if req.freq is not None or req.days is not None or req.time_hhmm is not None or req.tz_name is not None:
            base_rule = dict(existing.get("recurrence_rule") or {})
            if req.freq is not None:
                base_rule["freq"] = req.freq
            if req.days is not None:
                base_rule["days"] = req.days
            if req.time_hhmm is not None:
                base_rule["time_hhmm"] = req.time_hhmm
            if req.tz_name is not None:
                base_rule["tz_name"] = req.tz_name
            normalized, err = normalize_recurrence_rule(
                base_rule,
                user_work_days=user.get("work_days"),
                default_offset_minutes=int(user.get("timezone_offset_minutes", 120) or 120),
            )
            if err or normalized is None:
                raise HTTPException(status_code=422, detail=f"قاعدة التكرار غير صالحة ({err}).")
            next_rule = normalized
        res = database.manage_recurring_series(
            user_id=existing["user_id"],
            reminder_id=reminder_id,
            scope=req.scope,
            paused=req.paused,
            title=req.title,
            due_at=req.due_at,
            notes=req.notes,
            recurrence_rule=next_rule,
        )
        if not res.get("reminder"):
            raise HTTPException(status_code=404, detail="Reminder not found")
        return res

    @app.get("/users/{user_id}/reminders/followups")
    def pending_followups(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        allowed, reason = database.can_send_proactive_followup(user_id)
        if not allowed:
            return {"followups": [], "allowed": False, "reason": reason}
        reminders = database.list_reminders(user_id)
        needs_checkin = [
            r
            for r in reminders
            if r["status"] in {"snoozed", "passed"}
            and (r["snooze_count"] + r["pass_count"] >= 2)
        ]
        return {"followups": needs_checkin, "allowed": True, "reason": "ok"}

    # --- Stage 1: Help Me Start & Timestamp-Based Focus Sessions ---
    @app.post("/users/{user_id}/help-start")
    def help_me_start(
        user_id: str, req: HelpStartRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if req.user_id != user_id:
            raise HTTPException(status_code=403, detail="User mismatch.")
        try:
            service = ChatService(database, ai_client)
            return service.suggest_help_start(
                user_id=user_id,
                task_title=req.task_title,
                source_type=req.source_type,
                source_id=req.source_id,
                current_step=req.current_step,
                shrink=req.shrink,
                change_task=req.change_task,
            )
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc

    @app.get("/users/{user_id}/focus-sessions")
    def list_focus_sessions(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"sessions": database.list_focus_sessions(user_id)}

    @app.get("/users/{user_id}/focus-sessions/active")
    def get_active_focus_session(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"session": database.get_active_focus_session(user_id)}

    @app.post("/focus-sessions")
    def start_focus_session(
        req: FocusSessionCreateRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        try:
            sess = database.create_focus_session(
                user_id=req.user_id,
                task_title=req.task_title,
                duration_minutes=req.duration_minutes,
                source_type=req.source_type,
                source_id=req.source_id,
                step_text=req.step_text,
            )
            return {"session": sess}
        except ValueError as exc:
            if str(exc) == "active_session_exists":
                active = database.get_active_focus_session(req.user_id)
                raise HTTPException(
                    status_code=409,
                    detail={
                        "message": "توجد جلسة تركيز نشطة حاليًا — أنهِها أو استكملها قبل بدء جلسة جديدة.",
                        "active_session": active,
                    },
                ) from exc
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.patch("/focus-sessions/{session_id}")
    def update_focus_session(
        session_id: str, req: FocusSessionActionRequest, request: Request
    ) -> dict[str, Any]:
        existing = database.get_focus_session(session_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Focus session not found")
        _require_auth_user(request, existing["user_id"])
        if req.action == "pause":
            updated = database.pause_focus_session(session_id)
        elif req.action == "resume":
            updated = database.resume_focus_session(session_id)
        elif req.action == "save_checkpoint":
            updated = database.save_focus_checkpoint(
                session_id, req.where_left_off or ""
            )
        elif req.action == "dismiss_resume":
            updated = database.dismiss_focus_resume_card(session_id)
        elif req.action == "restart":
            updated = database.restart_focus_session(
                session_id,
                duration_minutes=req.duration_minutes,
                step_text=req.step_text,
            )
        else:
            outcome = req.outcome or "ended_early"
            updated = database.finish_focus_session(session_id, outcome=outcome)
        return {"session": updated}

    def _ics_escape(text: str) -> str:
        return (
            text.replace("\\", "\\\\")
            .replace(";", "\\;")
            .replace(",", "\\,")
            .replace("\r\n", "\\n")
            .replace("\n", "\\n")
        )

    @app.get("/users/{user_id}/reminders/calendar.ics")
    def export_reminders_ics(user_id: str, request: Request) -> Response:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        reminders = database.list_reminders(user_id)
        lines = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Virtual Mum//Smart Reminders//AR",
            "CALSCALE:GREGORIAN",
            "X-WR-CALNAME:Virtual Mum Reminders",
        ]
        now_stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        for rem in reminders:
            if rem.get("status") == "done":
                continue
            try:
                dt = datetime.fromisoformat(str(rem["due_at"]).replace("Z", "+00:00"))
                if dt.tzinfo is None:
                    dt = dt.replace(tzinfo=timezone(timedelta(minutes=120)))
                dt_utc = dt.astimezone(timezone.utc)
                dt_end = dt_utc + timedelta(minutes=30)
            except Exception:
                continue
            uid_clean = rem["id"]
            summary = _ics_escape(str(rem.get("title") or "تذكير من Virtual Mum"))
            desc = _ics_escape(str(rem.get("notes") or "تذكير ذكي من Virtual Mum ❤️"))
            lines.extend(
                [
                    "BEGIN:VEVENT",
                    f"UID:{uid_clean}@virtualmum.app",
                    f"DTSTAMP:{now_stamp}",
                    f"DTSTART:{dt_utc.strftime('%Y%m%dT%H%M%SZ')}",
                    f"DTEND:{dt_end.strftime('%Y%m%dT%H%M%SZ')}",
                    f"SUMMARY:{summary}",
                    f"DESCRIPTION:{desc}",
                    "BEGIN:VALARM",
                    "TRIGGER:-PT5M",
                    "ACTION:DISPLAY",
                    f"DESCRIPTION:{summary}",
                    "END:VALARM",
                    "END:VEVENT",
                ]
            )
        lines.append("END:VCALENDAR")
        ics_body = "\r\n".join(lines) + "\r\n"
        return Response(
            content=ics_body,
            media_type="text/calendar; charset=utf-8",
            headers={
                "Content-Disposition": 'attachment; filename="virtual_mum_reminders.ics"'
            },
        )

    # --- Emergency System ---
    @app.get("/users/{user_id}/emergency-contacts")
    def list_emergency_contacts(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"contacts": database.list_emergency_contacts(user_id)}

    @app.post("/emergency-contacts")
    def add_emergency_contact(
        req: EmergencyContactCreateRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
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
    def delete_emergency_contact(contact_id: str, request: Request) -> dict[str, Any]:
        contact = database.get_emergency_contact(contact_id)
        if not contact:
            raise HTTPException(status_code=404, detail="Contact not found")
        _require_auth_user(request, contact["user_id"])
        if not database.delete_emergency_contact(contact_id):
            raise HTTPException(status_code=404, detail="Contact not found")
        return {"deleted": True}

    @app.post("/sos/trigger")
    async def trigger_sos(req: SosTriggerRequest, request: Request) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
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
    def update_radar_presence(
        req: RadarPresenceRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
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
        request: Request,
        user_id: str,
        latitude: float = Query(..., ge=-90.0, le=90.0),
        longitude: float = Query(..., ge=-180.0, le=180.0),
        radius_km: float = Query(default=5.0, ge=0.2, le=50.0),
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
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
    def send_friend_request(
        req: FriendRequestCreate, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.requester_id)
        if req.requester_id == req.addressee_id:
            raise HTTPException(status_code=400, detail="Cannot add yourself as a friend")
        if not database.get_user(req.requester_id) or not database.get_user(
            req.addressee_id
        ):
            raise HTTPException(status_code=404, detail="User not found")
        if database.is_blocked_pair(req.requester_id, req.addressee_id):
            raise HTTPException(
                status_code=403,
                detail="لا يمكن إرسال طلب صداقة لوجود حظر بين الحسابين.",
            )
        return {"friendship": database.create_friend_request(req.requester_id, req.addressee_id)}

    @app.post("/radar/block")
    def block_radar_user(req: RadarBlockRequest, request: Request) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        if req.user_id == req.target_user_id:
            raise HTTPException(status_code=400, detail="Cannot block yourself")
        if not database.get_user(req.user_id) or not database.get_user(req.target_user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"block": database.block_user(req.user_id, req.target_user_id)}

    @app.delete("/radar/block/{target_user_id}")
    def unblock_radar_user(
        target_user_id: str, request: Request, user_id: str = Query(...)
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        return {"unblocked": database.unblock_user(user_id, target_user_id)}

    @app.get("/users/{user_id}/blocks")
    def list_blocked_users(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"blocks": database.list_blocked_users(user_id)}

    @app.post("/radar/report")
    def report_radar_user(req: RadarReportRequest, request: Request) -> dict[str, Any]:
        _require_auth_user(request, req.reporter_id)
        if req.reporter_id == req.target_user_id:
            raise HTTPException(status_code=400, detail="Cannot report yourself")
        if not database.get_user(req.reporter_id) or not database.get_user(req.target_user_id):
            raise HTTPException(status_code=404, detail="User not found")
        report = database.report_user(
            reporter_id=req.reporter_id,
            reported_id=req.target_user_id,
            reason=req.reason,
            details=req.details,
            also_block=req.also_block,
        )
        return {"report": report}

    # --- Web Push & Scheduled Reminder Dispatcher ---
    @app.get("/push/vapid-public-key")
    def get_vapid_public_key() -> dict[str, str]:
        svc = _get_push_service()
        return {"public_key": svc.public_key_b64}

    @app.post("/push/subscribe")
    def subscribe_web_push(
        req: PushSubscribeRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        sub = database.save_push_subscription(
            user_id=req.user_id,
            endpoint=req.endpoint,
            p256dh=req.p256dh,
            auth=req.auth,
            user_agent=req.user_agent,
        )
        return {"subscription": sub}

    @app.post("/users/{user_id}/push-test")
    def send_test_push(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        user = database.get_user(user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        subs = database.list_push_subscriptions(user_id)
        if not subs:
            return {"sent_count": 0, "reason": "no_subscriptions"}
        svc = _get_push_service()
        sent = 0
        for s in subs:
            res = svc.send_notification(
                subscription=s,
                title="Virtual Mum ❤️",
                body=f"أهلاً {user['display_name']}! إشعارات المتصفح شغالة بنجاح 🔔",
                url="/",
                tag="virtual-mum-test",
            )
            if res["sent"]:
                sent += 1
            elif res.get("gone"):
                database.delete_push_subscription_by_endpoint(s["endpoint"])
        return {"sent_count": sent, "subscriptions_checked": len(subs)}

    def _deliver_due_reminders(
        request: Request, due_reminders: list[dict[str, Any]]
    ) -> tuple[int, int, list[dict[str, Any]]]:
        svc = _get_push_service()
        push_sent = 0
        email_sent = 0
        delivered: list[dict[str, Any]] = []
        for rem in due_reminders:
            user = database.get_user(rem["user_id"])
            if not user:
                continue
            subs = database.list_push_subscriptions(user["id"])
            for s in subs:
                is_prayer_rem = str(rem.get("source_tag") or "").startswith("prayer:")
                if is_prayer_rem:
                    title = "🕌 مواقيت الصلاة — Virtual Mum"
                elif user.get("baseline_role") == "roasting_mum":
                    title = f"🔥 اصحى يا {user['display_name']}!"
                else:
                    title = "⏰ تذكير من Virtual Mum"
                res = svc.send_notification(
                    subscription=s,
                    title=title,
                    body=rem["title"],
                    url="/",
                    tag=f"rem-{rem['id']}",
                )
                if res["sent"]:
                    push_sent += 1
                elif res.get("gone"):
                    database.delete_push_subscription_by_endpoint(s["endpoint"])
            if user.get("email_notifications") and not rem.get("email_sent_at"):
                eres = email_svc.send_reminder_email(
                    user=user,
                    reminder=rem,
                    app_url=_request_origin(request),
                    is_manual_nudge=True,
                )
                if eres.get("sent"):
                    email_sent += 1
                    database.mark_reminder_email_sent(rem["id"])
            updated_rem = database.mark_reminder_push_sent(rem["id"]) or rem
            delivered.append(updated_rem)
        return push_sent, email_sent, delivered

    def _run_due_dispatch(request: Request) -> dict[str, Any]:
        secret = cfg.effective_cron_secret
        if secret:
            auth_header = (request.headers.get("authorization") or "").strip()
            query_secret = (request.query_params.get("secret") or "").strip()
            if auth_header != f"Bearer {secret}" and query_secret != secret:
                raise HTTPException(status_code=401, detail="Unauthorized cron trigger.")
        due_reminders = database.list_due_reminders()
        for uid in database.list_users_with_prayer_notifications():
            try:
                database.sync_prayer_reminders(uid)
            except Exception:
                pass
        push_sent, email_sent, delivered = _deliver_due_reminders(request, due_reminders)
        return {
            "due_processed": len(delivered),
            "push_sent": push_sent,
            "email_sent": email_sent,
        }

    @app.post("/users/{user_id}/check-due-reminders")
    def check_user_due_reminders(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        if database.get_prayer_settings(user_id).get("notify_enabled"):
            try:
                database.sync_prayer_reminders(user_id)
            except Exception:
                pass
        due_reminders = database.list_due_reminders(user_id=user_id)
        push_sent, email_sent, delivered = _deliver_due_reminders(request, due_reminders)
        return {
            "due_reminders": delivered,
            "push_sent": push_sent,
            "email_sent": email_sent,
        }

    @app.api_route("/cron/dispatch-due", methods=["GET", "POST"])
    def dispatch_due_reminders(request: Request) -> dict[str, Any]:
        return _run_due_dispatch(request)

    # --- Daily Brief, Mood Journal, Weekly Insights & Habits ---
    @app.get("/users/{user_id}/daily-brief")
    def get_daily_brief(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        user = database.get_user(user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        now_local = datetime.now(timezone.utc) + timedelta(
            minutes=int(user.get("timezone_offset_minutes", 120))
        )
        is_morning = 5 <= now_local.hour < 15
        reminders = database.list_reminders(user_id)
        pending = [r for r in reminders if r["status"] in {"pending", "snoozed"}]
        habits = database.list_habits(user_id)
        top_streak = max((int(h["current_streak"]) for h in habits), default=0)
        name = user["display_name"]
        role = user.get("baseline_role", "warm_companion")
        age_val = user.get("age")
        is_fem = user.get("user_gender") == "female"
        hero_title = "يا بطلة" if is_fem else "يا بطل"

        if is_morning:
            if role == "roasting_mum":
                headline = f"صباح الفل يا {name}! يلا فكّنا من النوم 🔥"
                message = (
                    f"عندك {len(pending)} مهام منتظراك وأعلى سلسلة عادات {top_streak} يوم — "
                    + ("ابدئي بأصغر خطوة دلوقتي بدل التسويف!" if is_fem else "ابدأ بأصغر خطوة دلوقتي بدل ما تسوّف!")
                )
            elif age_val is not None and age_val < 18:
                headline = f"صباح النور {hero_title} {name} 🌟"
                message = (
                    f"يوم دراسي/ممتع جديد! معاك {len(pending)} مهام اليوم"
                    + (f" وسلسلة التزام {top_streak} أيام 🔥." if top_streak > 0 else " — اشرب مية وابدأ بهدوء.")
                )
            else:
                headline = f"صباح الخير يا {name} ☀️"
                message = (
                    f"يومك قدامك! لديك {len(pending)} مهام نشطة"
                    + (f" وسلسلة عادات {top_streak} أيام 🔥." if top_streak > 0 else "، وأنا معاك خطوة بخطوة ❤️.")
                )
            checkin_question = "إيه أهم حاجة حابب تنجزها النهارده؟" if not is_fem else "إيه أهم حاجة حابة تنجزيها النهارده؟"
        else:
            if role == "roasting_mum":
                headline = f"مساء النشاط يا {name} 🌙"
                message = (
                    f"باقي {len(pending)} مهام مفتوحة — خلّصت اللي عليك النهارده ولا قضّيتها فرجة؟ 😂"
                    if not is_fem
                    else f"باقي {len(pending)} مهام مفتوحة — خلّصتي اللي عليكي النهارده ولا قضّيتيها فرجة؟ 😂"
                )
            else:
                headline = f"مساء الهدوء يا {name} 🌙"
                message = (
                    "يومك كان عامل إزاي النهارده؟ سجل مزاجك السريع وبص على تذكيراتك قبل ما ترتاح."
                    if not is_fem
                    else "يومك كان عامل إزاي النهارده؟ سجلي مزاجك السريع وبصي على تذكيراتك قبل ما ترتاحي."
                )
            checkin_question = "كيف كان يومك ومشاعرك النهارده؟"

        streak_milestone: str | None = None
        if top_streak >= 7:
            streak_milestone = (
                f"🎉 {top_streak} أيام التزام متواصلة! أمي فخورة بيكي أوي 💪❤️"
                if is_fem
                else f"🎉 {top_streak} أيام التزام متواصلة! أمي فخورة بيك أوي 💪❤️"
            )

        return {
            "period": "morning" if is_morning else "evening",
            "headline": headline,
            "message": message,
            "checkin_question": checkin_question,
            "pending_reminders_count": len(pending),
            "pending_reminders": pending[:5],
            "habits_count": len(habits),
            "top_streak": top_streak,
            "streak_milestone": streak_milestone,
        }

    # --- Editable Daily Study/Task List & Azkar Counter ---
    @app.get("/users/{user_id}/daily-plan")
    def get_daily_plan(
        user_id: str,
        request: Request,
        plan_date: str | None = Query(default=None, pattern=r"^\d{4}-\d{2}-\d{2}$"),
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        target_date = plan_date or database.user_local_date(user_id)
        return {
            "plan_date": target_date,
            "items": database.list_daily_plan_items(user_id, target_date),
            "azkar": database.get_daily_azkar(user_id, target_date),
        }

    @app.put("/users/{user_id}/daily-plan")
    def save_daily_plan(
        user_id: str, req: DailyPlanSaveRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        try:
            saved = database.save_daily_plan_items(
                user_id=user_id,
                plan_date=req.plan_date,
                items=[item.model_dump() for item in req.items],
                timezone_offset_minutes=req.timezone_offset_minutes,
            )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        return {
            **saved,
            "azkar": database.get_daily_azkar(user_id, req.plan_date),
        }

    @app.post("/users/{user_id}/tasks/breakdown")
    def suggest_task_breakdown(
        user_id: str, req: TaskBreakdownSuggestRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        try:
            service = ChatService(database, ai_client)
            return service.suggest_task_breakdown(
                user_id=user_id,
                task_title=req.task_title,
                source_type=req.source_type,
                source_id=req.source_id,
            )
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc

    @app.patch("/users/{user_id}/daily-plan/items/{item_id}/steps")
    def update_daily_plan_item_steps(
        user_id: str,
        item_id: str,
        req: TaskStepsSaveRequest,
        request: Request,
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        updated = database.update_daily_plan_item_steps(
            user_id, item_id, [s.model_dump() for s in req.steps]
        )
        if not updated:
            raise HTTPException(status_code=404, detail="Daily plan item not found")
        steps_list = updated.get("steps") or []
        all_done = bool(steps_list) and all(bool(s.get("is_done")) for s in steps_list)
        return {"item": updated, "all_steps_done": all_done}

    @app.patch("/users/{user_id}/daily-plan/items/{item_id}")
    def toggle_daily_plan_item(
        user_id: str,
        item_id: str,
        req: DailyPlanToggleRequest,
        request: Request,
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        updated = database.toggle_daily_plan_item_done(
            user_id, item_id, req.is_done
        )
        if not updated:
            raise HTTPException(status_code=404, detail="Daily plan item not found")
        return {"item": updated}

    @app.post("/users/{user_id}/daily-plan/items/{item_id}/rollover")
    def rollover_daily_plan_item(
        user_id: str,
        item_id: str,
        req: DailyPlanRolloverRequest,
        request: Request,
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        moved = database.rollover_daily_plan_item(
            user_id=user_id,
            item_id=item_id,
            target_date=req.target_date,
            move_reminder=req.move_reminder,
            timezone_offset_minutes=req.timezone_offset_minutes,
        )
        if not moved:
            raise HTTPException(
                status_code=400,
                detail="لا يمكن نقل مهمة غير موجودة أو مكتملة بالفعل.",
            )
        return {"item": moved}

    @app.get("/users/{user_id}/daily-closure")
    def get_daily_closure(
        user_id: str,
        request: Request,
        plan_date: str | None = Query(default=None, pattern=r"^\d{4}-\d{2}-\d{2}$"),
        timezone_offset_minutes: int | None = Query(default=None, ge=-720, le=840),
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        target_date = plan_date or database.user_local_date(
            user_id, timezone_offset_minutes=timezone_offset_minutes
        )
        return database.get_daily_closure_summary(
            user_id,
            target_date,
            timezone_offset_minutes=timezone_offset_minutes,
        )

    @app.post("/users/{user_id}/daily-closure")
    def save_daily_closure(
        user_id: str, req: DailyClosureSaveRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        try:
            return database.save_daily_closure(
                user_id=user_id,
                plan_date=req.plan_date,
                decisions=[d.model_dump() for d in req.decisions],
                tomorrow_priorities=[p.model_dump() for p in req.tomorrow_priorities],
                note=req.note,
                timezone_offset_minutes=req.timezone_offset_minutes,
            )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.post("/users/{user_id}/daily-plan/azkar/tap")
    def tap_daily_azkar(
        user_id: str, req: AzkarTapRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        try:
            azkar = database.tap_daily_zekr(
                user_id=user_id,
                plan_date=req.plan_date,
                zekr_key=req.zekr_key,
                increment=req.increment,
                reset=req.reset,
            )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        return {"plan_date": req.plan_date, "azkar": azkar}

    # --- Prayer Times & Automatic Notifications ---
    @app.get("/users/{user_id}/prayer-times")
    def get_user_prayer_times(
        user_id: str,
        request: Request,
        latitude: float | None = Query(default=None, ge=-90.0, le=90.0),
        longitude: float | None = Query(default=None, ge=-180.0, le=180.0),
        method: str | None = Query(default=None),
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        user = database.get_user(user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        settings = database.get_prayer_settings(user_id)
        if latitude is not None and longitude is not None:
            settings = {**settings, "latitude": latitude, "longitude": longitude}
        if method in {"egypt", "makkah", "mwl", "karachi"}:
            settings = {**settings, "method": method}
        tz_offset = int(user.get("timezone_offset_minutes", 120) or 120)
        if settings.get("notify_enabled") and latitude is None:
            database.sync_prayer_reminders(user_id)
        return get_prayer_schedule_for_user(
            settings=settings,
            timezone_offset_minutes=tz_offset,
        )

    @app.put("/users/{user_id}/prayer-settings")
    def update_user_prayer_settings(
        user_id: str, req: PrayerSettingsUpdateRequest, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        user = database.get_user(user_id)
        if not user:
            raise HTTPException(status_code=404, detail="User not found")
        if req.timezone_offset_minutes is not None:
            user = (
                database.update_user_consents(
                    user_id,
                    timezone_offset_minutes=req.timezone_offset_minutes,
                )
                or user
            )
        saved = database.save_prayer_settings(
            user_id=user_id,
            city_name=req.city_name.strip(),
            latitude=req.latitude,
            longitude=req.longitude,
            method=req.method,
            notify_enabled=req.notify_enabled,
            lead_minutes=req.lead_minutes,
            enabled_prayers=list(req.enabled_prayers),
        )
        synced = database.sync_prayer_reminders(user_id)
        tz_offset = int(user.get("timezone_offset_minutes", 120) or 120)
        schedule = get_prayer_schedule_for_user(
            settings=saved,
            timezone_offset_minutes=tz_offset,
        )
        return {
            **schedule,
            "synced_reminders": synced,
        }

    @app.post("/tts")
    def synthesize_tts(req: TtsSynthesizeRequest, request: Request) -> dict[str, Any]:
        """Generate high-quality neural male or female speech using Gemini 3.8 TTS."""
        if req.user_id:
            _require_auth_user(request, req.user_id)
        elif len(req.text) > 220:
            raise HTTPException(
                status_code=401, detail="يرجى تسجيل الدخول لتحويل النصوص الطويلة إلى صوت."
            )
        user = database.get_user(req.user_id) if req.user_id else None
        voice_gender = req.voice_gender or (user.get("voice_gender") if user else "female") or "female"
        role = req.baseline_role or (user.get("baseline_role") if user else "warm_companion") or "warm_companion"
        locale = req.locale or (user.get("locale") if user else "ar_eg") or "ar_eg"
        client = _get_ai_client()
        synth_fn = getattr(client, "synthesize_speech", None)
        if synth_fn is None:
            raise HTTPException(
                status_code=501, detail="Neural TTS not supported on configured AI client."
            )
        try:
            return synth_fn(
                text=req.text,
                voice_gender=voice_gender,
                baseline_role=role,
                locale=locale,
            )
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        except Exception as exc:
            raise HTTPException(
                status_code=503, detail=f"تعذر توليد الصوت الذكي الآن: {exc}"
            ) from exc

    @app.post("/moods")
    def create_mood_log(req: MoodLogCreateRequest, request: Request) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"mood": database.add_mood_log(req.user_id, req.mood, req.energy, req.note)}

    @app.get("/users/{user_id}/moods")
    def list_mood_logs(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"moods": database.list_mood_logs(user_id)}

    @app.get("/users/{user_id}/insights/weekly")
    def weekly_insights(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"insights": database.get_weekly_insights(user_id)}

    @app.post("/habits")
    def create_habit(req: HabitCreateRequest, request: Request) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"habit": database.create_habit(req.user_id, req.title, req.frequency)}

    @app.get("/users/{user_id}/habits")
    def list_habits(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"habits": database.list_habits(user_id)}

    @app.post("/habits/{habit_id}/checkin")
    def checkin_habit(
        habit_id: str, request: Request, req: HabitCheckinRequest | None = None
    ) -> dict[str, Any]:
        existing = database.get_habit(habit_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Habit not found")
        _require_auth_user(request, existing["user_id"])
        updated = database.checkin_habit(
            habit_id, req.local_date if req else None
        )
        if not updated:
            raise HTTPException(status_code=404, detail="Habit not found")
        user = database.get_user(existing["user_id"])
        is_fem = bool(user and user.get("user_gender") == "female")
        streak = int(updated.get("current_streak") or 0)
        milestone_message: str | None = None
        if streak >= 7:
            milestone_message = (
                f"🎉 {streak} أيام التزام متواصلة! أمي فخورة بيكي أوي 💪❤️"
                if is_fem
                else f"🎉 {streak} أيام التزام متواصلة! أمي فخورة بيك أوي 💪❤️"
            )
        return {"habit": updated, "milestone_message": milestone_message}

    @app.delete("/habits/{habit_id}")
    def delete_habit(habit_id: str, request: Request) -> dict[str, Any]:
        existing = database.get_habit(habit_id)
        if not existing:
            raise HTTPException(status_code=404, detail="Habit not found")
        _require_auth_user(request, existing["user_id"])
        if not database.delete_habit(habit_id):
            raise HTTPException(status_code=404, detail="Habit not found")
        return {"deleted": True}

    # --- Anonymous Conversion Funnel Telemetry & Protected Admin Analytics ---
    @app.post("/analytics/event")
    def record_funnel_event(req: FunnelEventRequest) -> dict[str, Any]:
        database.log_funnel_event(
            event_name=req.event_name,
            placement=req.placement,
            visitor_id=req.visitor_id,
            time_to_click_ms=req.time_to_click_ms,
            path=req.path,
        )
        return {"recorded": True}

    @app.get("/admin/analytics")
    def admin_analytics(request: Request) -> dict[str, Any]:
        _require_admin(request)
        return {"analytics": database.get_analytics_summary()}

    @app.get("/users/{user_id}/friends")
    def list_friends(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
        if not database.get_user(user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"friendships": database.list_friendships(user_id)}

    @app.post("/friends/{friendship_id}/respond")
    def respond_friend(
        friendship_id: str, req: FriendRequestRespond, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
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
        friendship_id: str, req: FriendLocationShareUpdate, request: Request
    ) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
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
    def create_goal(req: SharedGoalCreateRequest, request: Request) -> dict[str, Any]:
        _require_auth_user(request, req.user_id)
        if not database.get_user(req.user_id):
            raise HTTPException(status_code=404, detail="User not found")
        return {"goal": database.add_shared_goal(req.user_id, req.title, req.category)}

    @app.get("/users/{user_id}/goals")
    def list_goals(user_id: str, request: Request) -> dict[str, Any]:
        _require_auth_user(request, user_id)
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
