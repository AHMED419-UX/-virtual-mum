"""Pydantic schemas for Virtual Mum API."""

from typing import Any, Literal, Optional
from pydantic import BaseModel, Field


BaselineRole = Literal[
    "warm_companion", "encouraging_friend", "calm_organizer", "roasting_mum"
]
UserGender = Literal["male", "female", "unspecified"]
VoiceGender = Literal["female", "male"]
ReminderStatus = Literal["pending", "done", "passed", "snoozed"]
MemoryCategory = Literal[
    "identity",
    "interest",
    "goal",
    "habit",
    "preference",
    "event",
    "schedule",
    "wellbeing",
    "general",
]


class UserCreateRequest(BaseModel):
    display_name: str = Field(..., min_length=1, max_length=100)
    locale: str = Field(default="ar_eg", max_length=20)
    baseline_role: BaselineRole = "warm_companion"
    user_gender: UserGender = "unspecified"
    age: Optional[int] = Field(default=None, ge=13, le=120)
    voice_gender: VoiceGender = "female"
    radar_opt_in: bool = False
    incognito_default: bool = False
    location_consent: bool = False
    email: Optional[str] = Field(default=None, max_length=254)
    notification_email: Optional[str] = Field(default=None, max_length=254)
    email_notifications: bool = False
    age_verified_18: bool = False
    radar_night_hide: bool = True
    timezone_offset_minutes: int = Field(default=120, ge=-720, le=840)
    terms_accepted: bool = True
    guardian_consent: bool = False


class EmailNotificationSettingsRequest(BaseModel):
    notification_email: Optional[str] = Field(default=None, max_length=254)
    email_notifications: Optional[bool] = None


class GoogleTokenExchangeRequest(BaseModel):
    token: str = Field(..., min_length=10)


class UserUpdateConsentRequest(BaseModel):
    radar_opt_in: Optional[bool] = None
    incognito_default: Optional[bool] = None
    location_consent: Optional[bool] = None
    age_verified_18: Optional[bool] = None
    radar_night_hide: Optional[bool] = None
    timezone_offset_minutes: Optional[int] = Field(default=None, ge=-720, le=840)
    user_gender: Optional[UserGender] = None
    age: Optional[int] = Field(default=None, ge=13, le=120)
    voice_gender: Optional[VoiceGender] = None
    guardian_consent: Optional[bool] = None
    terms_accepted: Optional[bool] = None


class ContactMessageRequest(BaseModel):
    user_id: Optional[str] = None
    name: str = Field(..., min_length=1, max_length=100)
    email: Optional[str] = Field(default=None, max_length=254)
    category: Literal["support", "privacy", "abuse_report", "feedback"] = "support"
    message: str = Field(..., min_length=5, max_length=3000)


class TtsSynthesizeRequest(BaseModel):
    user_id: Optional[str] = None
    text: str = Field(..., min_length=1, max_length=1500)
    voice_gender: VoiceGender = "female"
    baseline_role: Optional[BaselineRole] = None
    locale: Optional[str] = Field(default=None, max_length=20)


class PushSubscribeRequest(BaseModel):
    user_id: str
    endpoint: str = Field(..., min_length=10, max_length=2000)
    p256dh: str = Field(..., min_length=10, max_length=512)
    auth: str = Field(..., min_length=6, max_length=256)
    user_agent: Optional[str] = Field(default=None, max_length=300)


class RadarBlockRequest(BaseModel):
    user_id: str
    target_user_id: str


class RadarReportRequest(BaseModel):
    reporter_id: str
    target_user_id: str
    reason: str = Field(..., min_length=2, max_length=120)
    details: Optional[str] = Field(default=None, max_length=1000)
    also_block: bool = True


class MoodLogCreateRequest(BaseModel):
    user_id: str
    mood: Literal["happy", "calm", "stressed", "tired", "sad"]
    energy: int = Field(default=3, ge=1, le=5)
    note: Optional[str] = Field(default=None, max_length=400)


class HabitCreateRequest(BaseModel):
    user_id: str
    title: str = Field(..., min_length=1, max_length=160)
    frequency: Literal["daily", "weekly"] = "daily"


class HabitCheckinRequest(BaseModel):
    local_date: Optional[str] = Field(default=None, max_length=20)


class PersonaBaselineUpdateRequest(BaseModel):
    baseline_role: BaselineRole


class PersonaTraits(BaseModel):
    preferred_language: str = "ar_eg"
    humor_level: int = Field(default=2, ge=1, le=5)
    formality_level: int = Field(default=2, ge=1, le=5)
    response_length: Literal["concise", "balanced", "detailed"] = "balanced"
    encouragement_style: Literal[
        "gentle_practical", "playful_upbeat", "calm_direct", "tough_love_roast"
    ] = "gentle_practical"
    check_in_frequency: Literal["low", "medium", "high"] = "medium"
    confidence_score: float = Field(default=0.35, ge=0.0, le=1.0)


class ChatRequest(BaseModel):
    user_id: str
    message: str = ""
    thread_id: Optional[str] = Field(default=None, max_length=80)
    is_incognito: Optional[bool] = None
    notifications_ready: Optional[bool] = None
    client_request_id: Optional[str] = Field(default=None, max_length=80)
    image_base64: Optional[str] = None
    image_mime_type: Optional[str] = None
    audio_base64: Optional[str] = None
    audio_mime_type: Optional[str] = None
    client_timezone_iso: Optional[str] = None


class ChatThreadCreateRequest(BaseModel):
    user_id: str
    title: Optional[str] = Field(default=None, max_length=80)


class ChatThreadRenameRequest(BaseModel):
    title: str = Field(..., min_length=1, max_length=80)


class MemoryCreateRequest(BaseModel):
    user_id: str
    category: MemoryCategory = "general"
    content: str = Field(..., min_length=1, max_length=1000)
    importance: int = Field(default=3, ge=1, le=5)
    user_verified: bool = True


class MemoryUpdateRequest(BaseModel):
    category: Optional[MemoryCategory] = None
    content: Optional[str] = Field(default=None, min_length=1, max_length=1000)
    importance: Optional[int] = Field(default=None, ge=1, le=5)
    user_verified: Optional[bool] = None


class ReminderCreateRequest(BaseModel):
    user_id: str
    title: str = Field(..., min_length=1, max_length=250)
    due_at: str = Field(..., description="ISO-8601 timestamp")
    notes: Optional[str] = None
    client_request_id: Optional[str] = Field(default=None, max_length=80)


class ReminderUpdateRequest(BaseModel):
    title: Optional[str] = Field(default=None, min_length=1, max_length=250)
    due_at: Optional[str] = None
    notes: Optional[str] = None


class ReminderActionRequest(BaseModel):
    action: Literal["done", "pass", "snooze"]
    snooze_minutes: int = Field(default=15, ge=5, le=10080)
    custom_due_at_iso: Optional[str] = None
    notifications_ready: Optional[bool] = None


class EmergencyContactCreateRequest(BaseModel):
    user_id: str
    contact_name: str = Field(..., min_length=1, max_length=100)
    phone_number: str = Field(..., min_length=3, max_length=30)
    relation: Optional[str] = None
    priority: int = Field(default=1, ge=1, le=10)


class SosTriggerRequest(BaseModel):
    user_id: str
    latitude: float = Field(..., ge=-90.0, le=90.0)
    longitude: float = Field(..., ge=-180.0, le=180.0)
    location_consent_confirmed: bool
    custom_message: Optional[str] = None


class RadarPresenceRequest(BaseModel):
    user_id: str
    latitude: float = Field(..., ge=-90.0, le=90.0)
    longitude: float = Field(..., ge=-180.0, le=180.0)
    current_goal: Optional[str] = Field(default=None, max_length=160)
    is_visible: bool = True


class FriendRequestCreate(BaseModel):
    requester_id: str
    addressee_id: str


class FriendRequestRespond(BaseModel):
    user_id: str
    decision: Literal["accepted", "rejected"]


class FriendLocationShareUpdate(BaseModel):
    user_id: str
    share_exact_location: bool
    duration_minutes: int = Field(default=30, ge=5, le=240)


class SharedGoalCreateRequest(BaseModel):
    user_id: str
    title: str = Field(..., min_length=1, max_length=200)
    category: str = Field(default="study", max_length=50)


class TaskStepPayload(BaseModel):
    id: Optional[str] = None
    title: str = Field(..., min_length=1, max_length=250)
    is_done: bool = False
    position: int = Field(default=0, ge=0, le=20)


class TaskBreakdownSuggestRequest(BaseModel):
    task_title: str = Field(..., min_length=1, max_length=300)
    source_type: Literal["chat", "daily_plan", "reminder"] = "chat"
    source_id: Optional[str] = None


class TaskStepsSaveRequest(BaseModel):
    steps: list[TaskStepPayload] = Field(default_factory=list, max_length=8)


class DailyPlanItemInput(BaseModel):
    id: Optional[str] = None
    category: str = Field(default="مذاكرة", min_length=1, max_length=60)
    details: str = Field(..., min_length=1, max_length=350)
    remind_at_time: Optional[str] = Field(default=None, pattern=r"^\d{1,2}:\d{2}$")
    remind_enabled: bool = False
    item_status: Optional[Literal["unscheduled", "scheduled", "done"]] = None
    is_done: bool = False
    steps: Optional[list[TaskStepPayload]] = None


class DailyPlanSaveRequest(BaseModel):
    plan_date: str = Field(..., pattern=r"^\d{4}-\d{2}-\d{2}$")
    items: list[DailyPlanItemInput] = Field(default_factory=list, max_length=50)
    timezone_offset_minutes: Optional[int] = Field(default=None, ge=-720, le=840)


class DailyPlanRolloverRequest(BaseModel):
    target_date: str = Field(..., pattern=r"^\d{4}-\d{2}-\d{2}$")
    move_reminder: bool = True
    timezone_offset_minutes: Optional[int] = Field(default=None, ge=-720, le=840)


class DailyClosureDecisionInput(BaseModel):
    item_id: str = Field(..., min_length=1, max_length=100)
    action: Literal["keep", "tomorrow", "later"] = "keep"
    target_date: Optional[str] = Field(default=None, pattern=r"^\d{4}-\d{2}-\d{2}$")
    move_reminder: bool = False


class DailyClosurePriorityInput(BaseModel):
    id: Optional[str] = None
    category: str = Field(default="مهامي", min_length=1, max_length=60)
    details: str = Field(..., min_length=1, max_length=350)


class DailyClosureSaveRequest(BaseModel):
    plan_date: str = Field(..., pattern=r"^\d{4}-\d{2}-\d{2}$")
    decisions: list[DailyClosureDecisionInput] = Field(default_factory=list, max_length=50)
    tomorrow_priorities: list[DailyClosurePriorityInput] = Field(
        default_factory=list, max_length=3
    )
    note: Optional[str] = Field(default=None, max_length=400)
    timezone_offset_minutes: Optional[int] = Field(default=None, ge=-720, le=840)


class DailyPlanToggleRequest(BaseModel):
    is_done: bool


class AzkarTapRequest(BaseModel):
    plan_date: str = Field(..., pattern=r"^\d{4}-\d{2}-\d{2}$")
    zekr_key: str = Field(..., min_length=1, max_length=60)
    increment: int = Field(default=1, ge=1, le=50)
    reset: bool = False


class PrayerSettingsUpdateRequest(BaseModel):
    city_name: str = Field(default="القاهرة", min_length=1, max_length=80)
    latitude: float = Field(default=30.0444, ge=-90.0, le=90.0)
    longitude: float = Field(default=31.2357, ge=-180.0, le=180.0)
    method: Literal["egypt", "makkah", "mwl", "karachi"] = "egypt"
    notify_enabled: bool = True
    lead_minutes: int = Field(default=0, ge=0, le=45)
    enabled_prayers: list[Literal["fajr", "dhuhr", "asr", "maghrib", "isha"]] = Field(
        default_factory=lambda: ["fajr", "dhuhr", "asr", "maghrib", "isha"]
    )
    timezone_offset_minutes: Optional[int] = Field(default=None, ge=-720, le=840)


class HelpStartRequest(BaseModel):
    user_id: str
    task_title: Optional[str] = Field(default=None, max_length=250)
    source_type: Literal["chat", "daily_plan", "reminder"] = "chat"
    source_id: Optional[str] = None
    current_step: Optional[str] = Field(default=None, max_length=400)
    shrink: bool = False
    change_task: bool = False
    client_timezone_iso: Optional[str] = None


class FocusSessionCreateRequest(BaseModel):
    user_id: str
    task_title: str = Field(..., min_length=1, max_length=250)
    source_type: Literal["chat", "daily_plan", "reminder"] = "chat"
    source_id: Optional[str] = None
    step_text: Optional[str] = Field(default=None, max_length=400)
    duration_minutes: int = Field(default=5, ge=1, le=180)


class FocusSessionActionRequest(BaseModel):
    action: Literal[
        "pause",
        "resume",
        "finish",
        "save_checkpoint",
        "dismiss_resume",
        "restart",
    ]
    outcome: Optional[
        Literal["done", "need_more_time", "could_not_start", "ended_early"]
    ] = None
    where_left_off: Optional[str] = Field(default=None, max_length=300)
    duration_minutes: Optional[int] = Field(default=None, ge=1, le=180)
    step_text: Optional[str] = Field(default=None, max_length=400)


class UserPreferencesUpdateRequest(BaseModel):
    user_gender: Optional[UserGender] = None
    voice_gender: Optional[VoiceGender] = None
    response_length_pref: Optional[Literal["concise", "balanced", "detailed"]] = None
    allow_nicknames: Optional[bool] = None
    preferred_focus_windows: Optional[str] = Field(default=None, max_length=160)
    clear_focus_windows: bool = False
    proactive_followup_enabled: Optional[bool] = None
    followup_daily_limit: Optional[int] = Field(default=None, ge=0, le=10)
    quiet_hours_start: Optional[str] = Field(default=None, pattern=r"^\d{2}:\d{2}$")
    quiet_hours_end: Optional[str] = Field(default=None, pattern=r"^\d{2}:\d{2}$")
    clear_quiet_hours: bool = False
    work_days: Optional[list[str]] = None
    clear_work_days: bool = False
    weekly_review_enabled: Optional[bool] = None


class RecurringReminderCreateRequest(BaseModel):
    user_id: str
    title: str = Field(..., min_length=1, max_length=250)
    freq: Literal["daily", "weekly", "workdays"] = "daily"
    days: Optional[list[str]] = None
    time_hhmm: str = Field(..., pattern=r"^\d{1,2}:\d{2}$")
    notes: Optional[str] = None
    tz_name: Optional[str] = Field(default=None, max_length=80)
    timezone_offset_minutes: Optional[int] = Field(default=None, ge=-720, le=840)
    client_request_id: Optional[str] = Field(default=None, max_length=80)


class RecurringSeriesPatchRequest(BaseModel):
    scope: Literal["this_only", "all_future"] = "all_future"
    paused: Optional[bool] = None
    title: Optional[str] = Field(default=None, min_length=1, max_length=250)
    due_at: Optional[str] = None
    notes: Optional[str] = None
    freq: Optional[Literal["daily", "weekly", "workdays"]] = None
    days: Optional[list[str]] = None
    time_hhmm: Optional[str] = Field(default=None, pattern=r"^\d{1,2}:\d{2}$")
    tz_name: Optional[str] = Field(default=None, max_length=80)


class StructuredAction(BaseModel):
    type: Literal[
        "focus_start",
        "reminder_card",
        "plan_draft",
        "recurrence_draft",
        "preference_confirm",
    ]
    task: Optional[str] = None
    task_title: Optional[str] = None
    full_task_context: Optional[str] = None
    step_text: Optional[str] = None
    duration: Optional[int] = None
    suggested_minutes: Optional[int] = None
    selected_minutes: Optional[int] = None
    available_minutes: Optional[int] = None
    label: str
    status: str = "ready"
    source_id: Optional[str] = None


class ChatResponse(BaseModel):
    reply: str
    is_incognito: bool
    thread_id: Optional[str] = None
    thread_title: Optional[str] = None
    detected_intent: Optional[str] = None
    detected_tone: Optional[str] = None
    structured_actions: list[StructuredAction] = Field(default_factory=list)
    crisis_support: Optional[dict[str, Any]] = None
    created_reminders: list[dict[str, Any]] = Field(default_factory=list)
    updated_reminders: list[dict[str, Any]] = Field(default_factory=list)
    deleted_reminder_ids: list[str] = Field(default_factory=list)
    tool_outcomes: list[dict[str, Any]] = Field(default_factory=list)
    start_suggestion: Optional[dict[str, Any]] = None
    plan_draft: Optional[dict[str, Any]] = None
    recurrence_draft: Optional[dict[str, Any]] = None
    preference_suggestion: Optional[dict[str, Any]] = None
    saved_memories: list[dict[str, Any]] = Field(default_factory=list)
    persona_traits: dict[str, Any] = Field(default_factory=dict)
    retrieved_memory_count: int = 0
    email_notifications: list[dict[str, Any]] = Field(default_factory=list)


class FunnelEventRequest(BaseModel):
    event_name: Literal[
        "landing_view", "cta_ready", "cta_click", "app_loaded", "first_chat_started"
    ]
    placement: Optional[str] = Field(default=None, max_length=40)
    visitor_id: Optional[str] = Field(default=None, max_length=80)
    time_to_click_ms: Optional[int] = Field(default=None, ge=0, le=3600000)
    path: Optional[str] = Field(default=None, max_length=120)
