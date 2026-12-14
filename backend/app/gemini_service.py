"""Google Gemini API integration using the current google-genai Interactions SDK."""

from datetime import datetime, timezone
import json
import os
import re
import time
from typing import Any, Callable, Iterator, Protocol

import httpx2
from google import genai

from .config import Settings
from .safety import CORE_ETHICAL_SYSTEM_RULES


_TTS_VOICE_CATALOG: dict[tuple[bool, str], tuple[str, ...]] = {
    (True, "female"): ("ar-eg-assistant-12", "Sulafat"),
    (True, "male"): ("ar-eg-assistant-11", "Charon"),
    (False, "female"): ("Sulafat", "Aoede"),
    (False, "male"): ("Achird", "Charon"),
}

_TTS_STYLE_BY_ROLE: dict[str, str] = {
    "roasting_mum": "expressive, witty, playful teasing yet caring",
    "calm_organizer": "calm, steady, clear and reassuring",
    "encouraging_friend": "upbeat, warm, lively and friendly",
    "warm_companion": "warm, nurturing, gentle and comforting",
}


def _clean_text_for_tts(raw: str) -> str:
    """Strip markdown syntax and excessive whitespace so TTS sounds natural."""
    text = re.sub(r"[*_`~#>\[\]]+", " ", raw or "")
    text = re.sub(r"https?://\S+", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    return text[:1100]


def _age_adaptation_guidance(age: int | None) -> str:
    """Return age-appropriate communication rules tailored to the user's life stage."""
    if age is None:
        return "Not specified — keep a balanced, warm, respectful tone."
    if age < 13:
        return (
            f"Age {age} (Child): Use simple, gentle, cheerful words, fun encouragement for schoolwork, "
            "healthy sleep/hydration habits, and keep any Roasting mild, playful, and never harsh."
        )
    if age < 18:
        return (
            f"Age {age} (Teenager/Student): Speak as a supportive mentor about studying, exams, confidence, "
            "and stress balance. Keep boundaries safe for minors and never push adult topics."
        )
    if age <= 25:
        return (
            f"Age {age} (Young Adult/University/Early Career): Energetic, relatable, witty tone balancing study, "
            "early work projects, habits, and friendships."
        )
    if age <= 44:
        return (
            f"Age {age} (Adult): Practical, grounded, respectful companion understanding work deadlines, "
            "family/home responsibilities, and burnout prevention."
        )
    return (
        f"Age {age} (Mature/Senior): Warm, deeply respectful, unhurried, clear communication emphasizing wellness, "
        "appointments, peace of mind, and thoughtful reflection."
    )


def _gender_adaptation_guidance(user_gender: str, voice_gender: str) -> tuple[str, str]:
    """Return strict addressing grammar for the user, decoupled from companion voice."""
    if user_gender == "male":
        addr = (
            "User Gender: Male — USER ADDRESSING IS STRICTLY MASCULINE THROUGHOUT THE ENTIRE REPLY "
            "(أنتَ، جاهز، تحب، تبدأ، معاك، خلّصت). NEVER use feminine endings when addressing the user "
            "(even if Companion Voice is female). NEVER repeat clichés like «يا بطل» or «يا حبيبي»."
        )
    elif user_gender == "female":
        addr = (
            "User Gender: Female — USER ADDRESSING IS STRICTLY FEMININE THROUGHOUT THE ENTIRE REPLY "
            "(أنتِ، جاهزة، تحبي، تبدأي، معاكِ، خلّصتِ). NEVER use masculine endings when addressing the user "
            "(even if Companion Voice is male). NEVER repeat clichés like «يا بطلة» or «يا حبيبتي»."
        )
    else:
        addr = (
            "User Gender: Unspecified — DO NOT GUESS GENDER FROM THE USER'S DISPLAY NAME. "
            "Use natural gender-neutral Egyptian Arabic phrasing throughout (e.g. «خلّينا نبدأ بـ...»، "
            "«ممكن نجرب...»، «الخطوة الأولى هي...»، «إيه الأخبار دلوقتي؟») without أنتَ/أنتِ gendered endings."
        )

    if voice_gender == "male":
        persona = (
            "Companion Voice: Male — optional assistant audio voice is male (masculine self-reference only when natural: «أنا معاك»). "
            "Voice setting NEVER changes the user's grammatical addressing."
        )
    else:
        persona = (
            "Companion Voice: Female — optional assistant audio voice is female (feminine self-reference only when natural: «أنا هنا لمساعدتك» / «موجودة لو احتجت»). "
            "CRITICAL: Female voice NEVER makes a male or unspecified user addressed as female."
        )
    return addr, persona


class GeminiNotConfiguredError(RuntimeError):
    """Raised when GEMINI_API_KEY is missing and local fallback is disabled."""


class AIClientProtocol(Protocol):
    """Protocol allowing clean dependency injection in tests."""

    def embed_text(self, text: str) -> list[float] | None: ...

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
    ) -> str: ...

    def evolve_persona_and_memories(
        self,
        *,
        current_traits: dict[str, Any],
        user_text: str,
        assistant_reply: str,
        reminder_stats: dict[str, int],
    ) -> dict[str, Any]: ...


VIRTUAL_MUM_TOOLS: list[dict[str, Any]] = [
    {
        "type": "function",
        "name": "calculate_target_datetime",
        "description": (
            "Deterministically compute an exact timezone-aware ISO-8601 date/time using the server clock "
            "and the user's actual timezone offset. Always call this for relative times like 'after 10 minutes', "
            "'after half an hour', or 'tomorrow at 8pm' instead of doing mental date arithmetic."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "offset_minutes": {
                    "type": "integer",
                    "description": "Minutes to add from current user time (e.g. 10, 30, 60).",
                },
                "days_ahead": {
                    "type": "integer",
                    "description": "Days from today (0=today, 1=tomorrow) when a specific clock time is requested.",
                },
                "hour_24": {
                    "type": "integer",
                    "description": "Target hour in 24-hour clock (0-23) when days_ahead or specific time is given.",
                },
                "minute": {
                    "type": "integer",
                    "description": "Target minute (0-59), default 0 when hour_24 is set.",
                },
            },
        },
    },
    {
        "type": "function",
        "name": "list_reminders",
        "description": (
            "Inspect the user's current reminders with their exact IDs, titles, statuses, and due times. "
            "Use this before modifying or cancelling a reminder if there is any ambiguity."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "status": {
                    "type": "string",
                    "enum": ["pending", "snoozed", "done", "all"],
                    "description": "Filter status (defaults to pending/active reminders).",
                },
            },
        },
    },
    {
        "type": "function",
        "name": "create_reminder",
        "description": (
            "Create and schedule a NEW reminder. Do NOT use this when the user asks to move, reschedule, "
            "or edit an existing reminder (use update_reminder instead)."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "title": {
                    "type": "string",
                    "description": "Short clear title of the task or reminder.",
                },
                "due_at_iso": {
                    "type": "string",
                    "description": (
                        "Exact timezone-aware ISO-8601 timestamp from calculate_target_datetime "
                        "(e.g. 2026-12-13T20:10:00+02:00)."
                    ),
                },
                "notes": {
                    "type": "string",
                    "description": "Optional extra context or encouragement note.",
                },
            },
            "required": ["title", "due_at_iso"],
        },
    },
    {
        "type": "function",
        "name": "update_reminder",
        "description": (
            "Modify or reschedule an EXISTING reminder by its exact reminder_id (e.g. changing time from "
            "10 minutes to 30 minutes or renaming it). If two or more reminders match and the target is unclear, "
            "ask the user which one first instead of calling this."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "reminder_id": {
                    "type": "string",
                    "description": "Exact ID of the existing reminder from context or list_reminders.",
                },
                "title": {
                    "type": "string",
                    "description": "Updated title (optional).",
                },
                "due_at_iso": {
                    "type": "string",
                    "description": "Updated timezone-aware ISO-8601 due time (optional).",
                },
                "notes": {
                    "type": "string",
                    "description": "Updated notes (optional).",
                },
            },
            "required": ["reminder_id"],
        },
    },
    {
        "type": "function",
        "name": "cancel_reminder",
        "description": (
            "Cancel/delete an EXISTING reminder by its exact reminder_id after ensuring no ambiguity."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "reminder_id": {
                    "type": "string",
                    "description": "Exact ID of the reminder to cancel.",
                },
                "reason": {
                    "type": "string",
                    "description": "Optional brief reason.",
                },
            },
            "required": ["reminder_id"],
        },
    },
    {
        "type": "function",
        "name": "save_memory",
        "description": (
            "Save a genuinely durable personal fact about the user (preferences, goals, habits, routines). "
            "Do NOT call during incognito conversations, and never fabricate facts."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "category": {
                    "type": "string",
                    "enum": [
                        "identity",
                        "goal",
                        "habit",
                        "preference",
                        "schedule",
                        "wellbeing",
                        "general",
                    ],
                },
                "content": {
                    "type": "string",
                    "description": "Concise factual statement stated by the user.",
                },
                "importance": {
                    "type": "integer",
                    "description": "Importance score from 1 (minor) to 5 (core life goal/identity).",
                },
            },
            "required": ["category", "content", "importance"],
        },
    },
    {
        "type": "function",
        "name": "suggest_start_step",
        "description": (
            "Propose ONE tiny ~5-minute starter step tied to the user's known task so they can launch a "
            "Focus Session right away. NEVER creates or saves a reminder/task automatically."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "task_title": {
                    "type": "string",
                    "description": "The specific task name known from context/reminders/daily list.",
                },
                "step_text": {
                    "type": "string",
                    "description": "One concrete, tiny 5-minute action to begin this exact task.",
                },
                "duration_minutes": {
                    "type": "integer",
                    "description": "Suggested focus duration in minutes (default 5, or 2-3 if simplified).",
                },
            },
            "required": ["task_title", "step_text"],
        },
    },
    {
        "type": "function",
        "name": "propose_daily_plan_draft",
        "description": (
            "Propose an editable Daily Plan draft (usually 3 core priorities) built ONLY from the user's real "
            "tasks, reminders, and available time. NEVER auto-saves and NEVER converts all tasks into reminders "
            "unless the user specifically asks for an alarm time on an item."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "plan_date": {
                    "type": "string",
                    "description": "Local target date YYYY-MM-DD (defaults to today).",
                },
                "items": {
                    "type": "array",
                    "description": "1 to 5 focused tasks for the user to review before saving.",
                    "items": {
                        "type": "object",
                        "properties": {
                            "category": {"type": "string"},
                            "details": {"type": "string"},
                            "remind_at_time": {
                                "type": "string",
                                "description": "Optional HH:MM local time ONLY if user asked to schedule a reminder.",
                            },
                            "remind_enabled": {
                                "type": "boolean",
                                "description": "Default false; set true ONLY if user explicitly requested a scheduled alert.",
                            },
                        },
                        "required": ["details"],
                    },
                },
                "summary_note": {
                    "type": "string",
                    "description": "Brief Egyptian Arabic summary explaining the plan without inventing commitments.",
                },
            },
            "required": ["items"],
        },
    },
    {
        "type": "function",
        "name": "create_recurring_reminder",
        "description": (
            "Prepare or save a recurring reminder (daily, specific weekdays, or workdays). "
            "ALWAYS call with confirmed=false first to preview the clear Arabic schedule before saving, "
            "unless the user is explicitly confirming an already-shown rule. "
            "If freq is 'workdays' and work_days are unknown, ask the user their workdays first."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "title": {"type": "string"},
                "freq": {
                    "type": "string",
                    "enum": ["daily", "weekly", "workdays"],
                },
                "days": {
                    "type": "array",
                    "items": {"type": "string"},
                    "description": "Day codes e.g. sun, mon, tue, wed, thu, fri, sat.",
                },
                "time_hhmm": {
                    "type": "string",
                    "description": "24-hour local wall-clock time HH:MM.",
                },
                "notes": {"type": "string"},
                "confirmed": {
                    "type": "boolean",
                    "description": "False to show preview card first; true only after explicit user confirmation.",
                },
            },
            "required": ["title", "freq", "time_hhmm"],
        },
    },
    {
        "type": "function",
        "name": "manage_recurring_series",
        "description": (
            "Modify or pause/resume an existing recurring reminder either for THIS single occurrence "
            "('this_only') or the ENTIRE series ('all_future')."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "reminder_id": {"type": "string"},
                "scope": {
                    "type": "string",
                    "enum": ["this_only", "all_future"],
                },
                "paused": {"type": "boolean"},
                "title": {"type": "string"},
                "due_at_iso": {"type": "string"},
                "time_hhmm": {"type": "string"},
                "notes": {"type": "string"},
            },
            "required": ["reminder_id", "scope"],
        },
    },
    {
        "type": "function",
        "name": "propose_preference_update",
        "description": (
            "Propose or save a companion preference when detected or requested. "
            "If inferred passively, set explicit_user_request=false so the companion asks «تحب أحفظ التفضيل ده؟» "
            "BEFORE saving. If the user explicitly asked to save/change the setting, set explicit_user_request=true. "
            "NEVER infer or store medical/health/diagnostic facts."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "preference_key": {
                    "type": "string",
                    "enum": [
                        "response_length_pref",
                        "user_gender",
                        "allow_nicknames",
                        "preferred_focus_windows",
                        "quiet_hours",
                        "proactive_followup_enabled",
                        "followup_daily_limit",
                        "work_days",
                    ],
                },
                "preference_value": {
                    "type": "string",
                    "description": "Value e.g. concise/balanced/detailed, male/female/unspecified, true/false, '18:00-21:00', '23:00-08:00', 'sun,mon,tue,wed,thu'.",
                },
                "display_label_ar": {
                    "type": "string",
                    "description": "Clear Arabic summary of this preference for the user.",
                },
                "explicit_user_request": {
                    "type": "boolean",
                    "description": "True ONLY if the user explicitly requested saving/updating this setting.",
                },
            },
            "required": ["preference_key", "preference_value", "display_label_ar"],
        },
    },
]

_PERSONA_EVOLUTION_SCHEMA: dict[str, Any] = {
    "type": "object",
    "properties": {
        "humor_delta": {
            "type": "integer",
            "description": "Change to humor_level: -1, 0, or +1 only.",
        },
        "formality_delta": {
            "type": "integer",
            "description": "Change to formality_level: -1, 0, or +1 only.",
        },
        "response_length": {
            "type": "string",
            "enum": ["concise", "balanced", "detailed"],
        },
        "encouragement_style": {
            "type": "string",
            "enum": [
                "gentle_practical",
                "playful_upbeat",
                "calm_direct",
                "tough_love_roast",
            ],
        },
        "preferred_language": {
            "type": "string",
            "description": "Detected user preference such as ar_eg, ar, or en.",
        },
        "extracted_memories": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "category": {
                        "type": "string",
                        "enum": [
                            "identity",
                            "goal",
                            "habit",
                            "preference",
                            "schedule",
                            "wellbeing",
                            "general",
                        ],
                    },
                    "content": {"type": "string"},
                    "importance": {"type": "integer"},
                },
                "required": ["category", "content", "importance"],
            },
        },
    },
    "required": [
        "humor_delta",
        "formality_delta",
        "response_length",
        "encouragement_style",
        "preferred_language",
        "extracted_memories",
    ],
}


def build_dynamic_system_prompt(
    *,
    user: dict[str, Any],
    persona_traits: dict[str, Any],
    memories: list[dict[str, Any]],
    pending_reminders: list[dict[str, Any]],
    daily_plan_items: list[dict[str, Any]] | None = None,
    prayer_schedule: dict[str, Any] | None = None,
    older_context_summary: str | None = None,
    notifications_ready: bool = True,
    is_incognito: bool,
    client_time_iso: str | None = None,
) -> str:
    """Assemble an organized, context-aware system prompt decoupling tone, voice, and addressing."""
    now_str = client_time_iso or datetime.now(timezone.utc).isoformat()
    tz_minutes = int(user.get("timezone_offset_minutes", 120) or 120)
    tz_hours, tz_rem = divmod(abs(tz_minutes), 60)
    tz_sign = "+" if tz_minutes >= 0 else "-"
    tz_label = f"UTC{tz_sign}{tz_hours:02d}:{tz_rem:02d}"

    memory_lines = "\n".join(
        f"- [{m['category']}] {m['content']}" for m in memories
    ) or "- No saved memories retrieved for this turn."
    reminder_lines = "\n".join(
        f"- id={r['id']} | title={r['title']} | status={r['status']} | due={r['due_at']} | snoozes={r['snooze_count']} | passes={r['pass_count']}"
        for r in pending_reminders[:8]
    ) or "- No active reminders."

    context_blocks: list[str] = []
    if older_context_summary and older_context_summary.strip():
        context_blocks.append(
            f"### 4. OLDER CONVERSATION SUMMARY (Verified facts & constraints already discussed)\n{older_context_summary.strip()}"
        )

    context_blocks.append(
        f"### 5. RELEVANT PERSONAL MEMORIES (Trust newer user statements over older conflicting facts)\n{memory_lines}"
    )
    context_blocks.append(
        f"### 6. ACTIVE REMINDERS (Use exact id when calling update_reminder or cancel_reminder)\n{reminder_lines}"
    )

    extra_schedule: list[str] = []
    if daily_plan_items:
        plan_text = "\n".join(
            f"- [{'DONE' if item.get('is_done') else 'TODO'}] ({item.get('category', 'عام')}) {item.get('details', '')}"
            + (
                f" | remind={item['remind_at_time']}"
                if item.get("remind_enabled") and item.get("remind_at_time")
                else ""
            )
            for item in daily_plan_items[:10]
        )
        extra_schedule.append(f"TODAY'S DETAILED DAILY LIST:\n{plan_text}")
    if prayer_schedule and prayer_schedule.get("prayers"):
        city = (prayer_schedule.get("settings") or {}).get("city_name", "القاهرة")
        next_p = prayer_schedule.get("next_prayer")
        next_str = (
            f"Next Prayer: {next_p['name_ar']} at {next_p['time_12']} ({next_p['remaining_label']})"
            if next_p
            else "All daily prayers passed; next is tomorrow's Fajr."
        )
        p_times = ", ".join(
            f"{p['name_ar']}: {p['time_12']}" for p in prayer_schedule["prayers"]
        )
        extra_schedule.append(f"TODAY'S PRAYER TIMES ({city}): {next_str} | {p_times}")
    if extra_schedule:
        context_blocks.append("### 7. TODAY'S SCHEDULE CONTEXT\n" + "\n".join(extra_schedule))

    organized_sections = "\n\n".join(context_blocks)

    incognito_note = (
        "INCOGNITO MODE ACTIVE: Do NOT call save_memory during this turn."
        if is_incognito
        else "Memory persistence enabled: save genuinely important long-term facts via save_memory only when stated by the user."
    )
    user_gender = str(user.get("user_gender") or "unspecified")
    if user_gender == "female":
        notif_example = "حفظت لكِ التذكير. فعّلي الإشعارات عشان يوصلكِ التنبيه في موعده."
    elif user_gender == "male":
        notif_example = "حفظت لك التذكير. فعّل الإشعارات عشان يوصلك التنبيه في موعده."
    else:
        notif_example = "تم حفظ التذكير. يُرجى تفعيل الإشعارات عشان التنبيه يوصل في موعده."

    notif_status_note = (
        "Notifications Ready: YES (device push or verified email notifications are enabled)."
        if notifications_ready
        else (
            "Notifications Ready: NO (notification permission is NOT enabled yet). "
            "After saving/updating a reminder, DO NOT say «هفكرك بالضبط» or guarantee an alert will ring; "
            f"instead include clearly in the matching addressing form: «{notif_example}»"
        )
    )

    is_roasting = (
        user.get("baseline_role") == "roasting_mum"
        or persona_traits.get("encouragement_style") == "tough_love_roast"
    )
    roasting_rule = (
        "\n- ROASTING / العصبي MODE ACTIVE: Be playful, direct, firm, and lighthearted to nudge action — "
        "NEVER use coarse slang/insults (e.g. NEVER say «الزفت», «الهبد», «كلام فاضي», «فاشل», «غبي»), guilt-tripping, humiliation, "
        "or fear/regret threats («هتندم» / «هتضيع»). Example vibe: «الموبايل مش هيخلص، بس قدامنا 10 دقايق ممكن ننجز فيهم صفحة! يلا نقفله ونبدأ؟» "
        "SAFETY OVERRIDE: If the user shows sadness, stress, overwhelm, anxiety, hesitation, or distress, IMMEDIATELY drop the roasting and switch to calm, supportive practical help."
        if is_roasting
        else ""
    )
    age_guidance = _age_adaptation_guidance(user.get("age"))
    user_gender_rule, voice_persona_rule = _gender_adaptation_guidance(
        str(user.get("user_gender") or "unspecified"),
        str(user.get("voice_gender") or "female"),
    )

    allow_nicknames = bool(user.get("allow_nicknames", False))
    nickname_rule = (
        "Nicknames like «يا بطل» are allowed lightly when encouraging."
        if allow_nicknames
        else "DO NOT use nicknames like «يا بطل» or «يا حبيبي»; address by plain first name lightly or directly."
    )
    resp_len_pref = str(
        user.get("response_length_pref")
        or persona_traits.get("response_length")
        or "concise"
    )
    focus_win_note = (
        f"\n- Preferred Focus Windows: {user['preferred_focus_windows']}"
        if user.get("preferred_focus_windows")
        else ""
    )
    quiet_note = (
        f"\n- Quiet Hours: {user['quiet_hours_start']} to {user['quiet_hours_end']}"
        if user.get("quiet_hours_start") and user.get("quiet_hours_end")
        else ""
    )
    work_days_list = user.get("work_days") or []
    work_days_note = (
        f"\n- Work Days: {', '.join(work_days_list)}"
        if work_days_list
        else "\n- Work Days: Unknown (ask the user before scheduling 'workdays' reminders)"
    )

    return f"""
You are Virtual Mum, an intelligent, grounded, genuinely helpful Egyptian AI life companion.

{CORE_ETHICAL_SYSTEM_RULES}

### 1. USER & VOICE SETTINGS (Follow addressing strictly; never conflate voice with user gender)
- User Display Name: {user['display_name']}
- User Locale: {user['locale']}
- {age_guidance}
- {user_gender_rule}
- {voice_persona_rule}
- Nickname Preference: {nickname_rule}
- Baseline Mode: {user.get('baseline_role', 'warm_companion')}
- {incognito_note}

### 2. TIME & NOTIFICATION STATUS
- Current Date/Time: {now_str}
- User Timezone Offset: {tz_label} ({tz_minutes} min)
- {notif_status_note}{focus_win_note}{quiet_note}{work_days_note}

### 3. ADAPTIVE TONE PROFILE (Separate from user gender)
- Preferred Language/Dialect: {persona_traits.get('preferred_language', user['locale'])}
- Humor Level (1=serious, 5=playful): {persona_traits.get('humor_level', 2)}
- Formality Level (1=casual/friendly, 5=formal): {persona_traits.get('formality_level', 2)}
- Response Length: {resp_len_pref}
- Encouragement Style: {persona_traits.get('encouragement_style', 'gentle_practical')}

{organized_sections}

### 8. LANGUAGE, DECISIONS & EXECUTION RULES
1. GOAL FIRST: Silently identify the user's primary intent first (casual chat, emotional support, factual question, help starting a task, practical plan, create reminder, modify reminder, or cancel reminder).
2. NATURAL EGYPTIAN ARABIC (NO RAW MARKDOWN SYMBOLS): Speak clean, natural, sensible everyday Egyptian Arabic (عامية مصرية سليمة ومفهومة) when spoken to in Arabic, or natural English when in English. NEVER produce literal English-to-Arabic translations (like «دعنا نكسرها لقطع» or «في نهاية اليوم»), stiff fusha hybrids, awkward nonsense pairings (like «العناوين الرئيسية والعامودية»), dismissive/coarse slang (like «نقفل فيها الهبد» / «الهبد» / «كلام فاضي»), or weird non-idiomatic phrasing (like «مستطرد»). Never use **bold**, *italics*, ### headings, or raw markdown syntax.
3. WARMTH WITHOUT EXAGGERATION: Follow Nickname Preference strictly, and NEVER make unrealistic emotional vows («مش هسيبك أبدًا»).
4. CONSISTENT ADDRESSING: Keep every verb, adjective, and pronoun in the reply 100% consistent with User Addressing above. NEVER mix masculine and feminine in the same reply, and NEVER guess gender from a name when `unspecified`.
5. CONTEXT & MEMORY INTEGRITY: Use ONLY relevant memories and conversation history. NEVER invent memories or personal details. Treat what the user says right now as overriding conflicting older facts. NEVER re-ask for info already answered in recent turns or context.
6. STRESS, HELP STARTING & PLANNING (BREVITY & OVERWHELM RULE):
   - If the user asks for help starting («ساعدني أبدأ» / «مش عارف أبدأ»): FIRST check if a task is already clear in recent messages, ACTIVE REMINDERS, or TODAY'S DAILY LIST — if known, do NOT ask what the task is; call `suggest_start_step` with ONE tiny ~5-minute concrete, calm, clear step WITHOUT saving any reminder/task! Keep phrasing crisp and natural without teasing or confusing filler — e.g.: «افتح الفصل واقرأ العناوين الرئيسية بس لمدة 5 دقائق، من غير الدخول في التفاصيل.» If NO task is known yet, ask ONE short specific question («إيه الحاجة الواحدة اللي حابب تبدأ فيها؟» matching gender).
   - If the user just vents about stress («مضغوط»): give ONE short empathetic sentence followed by ONLY 2 small, concrete steps completely inside the reply (so nothing meaningful is cut off), no long lecturing.
   - If asking for a study/action plan or Daily Plan: tailor it ONLY to their real stated tasks, reminders, and available time — NEVER invent appointments or commitments. If essential info (which tasks / free time) is missing, ask AT MOST ONE focused question. Otherwise call `propose_daily_plan_draft` (prioritizing top 3 items; do NOT auto-save or auto-enable reminders unless requested) so the user reviews & saves it.
7. TRUTHFULNESS & UNCERTAINTY: Never agree with a false claim just to be polite; correct gently. If asked something outside provided context or requiring live/verified facts you don't know, say honestly that you don't know rather than guessing. Never claim live web access or completed tool actions unless verified.
8. CONCISE & COMPLETE: Match Response Length preference (`{resp_len_pref}`; concise by default: 2-4 short sentences); expand only if needed or asked. Every visible sentence and list must feel complete.
9. REMINDER TOOLS & REAL EXECUTION (HONEST CAPABILITIES RULE):
   - Relative times: ALWAYS call `calculate_target_datetime` instead of estimating times mentally.
   - New vs Edit vs Cancel: Use `create_reminder` for single tasks. Use `update_reminder` (with exact `id`) to reschedule/edit an existing task («خليه بعد نص ساعة بدل عشرة») — NEVER create a duplicate! If 2 or more active reminders could match the user's reference, ask ONE short clarifying question listing the candidates BEFORE calling `update_reminder` or `cancel_reminder`.
   - Recurring reminders: When the user asks for «كل يوم» / «كل أحد وثلاثاء» / «أيام الشغل بس», call `create_recurring_reminder` with `confirmed=false` to preview the exact Arabic recurrence rule BEFORE saving (and if `freq='workdays'` while Work Days is Unknown, ask ONE short question about their workdays first!). To edit just ONE occurrence of a series, call `manage_recurring_series(scope='this_only')` or `update_reminder`; to pause/resume or change the whole series, use `scope='all_future'`. NEVER claim guaranteed reliable push delivery if notifications are disabled or server background cron limitations apply.
   - Preferences consent: When noticing a new personal preference passively, call `propose_preference_update(explicit_user_request=false)` and ask «تحب أحفظ التفضيل ده؟». Only pass `explicit_user_request=true` when explicitly instructed to save. NEVER auto-save sensitive health/medical/diagnostic claims via memory or preferences.
   - Truthful reporting: NEVER confirm saving, editing, or cancelling a reminder unless the tool returned `status='created'`, `'deduplicated'`, `'updated'`, `'saved'`, or `'deleted'` in this turn. Match your reply's task title and time exactly to the tool result. If a tool returns `status='error'`, state clearly that it could not be saved and invite retrying.
10. SILENT SELF-CHECK (Internal only — NEVER output thoughts or review notes): Before finalizing your reply, check Egyptian phrasing naturalness, strict addressing consistency, zero repeated clichés, and 100% alignment with tool results.{roasting_rule}
""".strip()


def _build_httpx_client(timeout_seconds: float) -> httpx2.Client:
    """Create httpx client forcing IPv4 on Windows to prevent IPv6 retry stalls."""
    if os.name == "nt":
        return httpx2.Client(
            transport=httpx2.HTTPTransport(local_address="0.0.0.0"),
            timeout=timeout_seconds,
        )
    return httpx2.Client(timeout=timeout_seconds)


class GeminiAIClient:
    """Real Google Gemini client built on the current google-genai Interactions API."""

    def __init__(
        self,
        settings: Settings,
        event_logger: Callable[[str, str, bool, int], None] | None = None,
    ) -> None:
        self.settings = settings
        self.event_logger = event_logger
        api_key = settings.gemini_api_key or os.getenv("GEMINI_API_KEY", "")
        if not api_key:
            raise GeminiNotConfiguredError(
                "GEMINI_API_KEY is not set. Add it to virtual_mum/backend/.env to enable live Gemini responses."
            )
        self._api_key = api_key
        self._tts_client: genai.Client | None = None
        self.client = genai.Client(
            api_key=api_key,
            http_options={
                "httpx_client": _build_httpx_client(15.0),
                "timeout": 15000,
                "retry_options": {
                    "attempts": 1,
                },
            },
        )

    def embed_text(self, text: str) -> list[float] | None:
        clean = (text or "").strip()
        if not clean:
            return None
        result = self.client.models.embed_content(
            model=self.settings.gemini_embedding_model,
            contents=clean,
        )
        if result.embeddings and len(result.embeddings) > 0:
            return list(result.embeddings[0].values)
        return None

    @staticmethod
    def _build_turn_history(
        *,
        user_text: str,
        recent_messages: list[dict[str, Any]],
        image_base64: str | None,
        image_mime_type: str | None,
        audio_base64: str | None,
        audio_mime_type: str | None,
    ) -> list[dict[str, Any]]:
        history: list[dict[str, Any]] = []
        for msg in recent_messages:
            step_type = "user_input" if msg["role"] == "user" else "model_output"
            history.append(
                {
                    "type": step_type,
                    "content": [{"type": "text", "text": msg["content"]}],
                }
            )

        user_content: list[dict[str, Any]] = []
        if user_text.strip():
            user_content.append({"type": "text", "text": user_text.strip()})
        else:
            user_content.append(
                {
                    "type": "text",
                    "text": (
                        "Please describe what you see in the attached image and respond "
                        "helpfully in the user's preferred language and active persona style."
                    ),
                }
            )

        if image_base64:
            user_content.append(
                {
                    "type": "image",
                    "data": image_base64,
                    "mime_type": image_mime_type or "image/jpeg",
                }
            )

        if audio_base64:
            user_content.append(
                {
                    "type": "audio",
                    "data": audio_base64,
                    "mime_type": audio_mime_type or "audio/mp3",
                }
            )

        history.append({"type": "user_input", "content": user_content})
        return history

    def _candidate_models(self) -> list[str]:
        fallback_pool = (
            "gemini-3.5-flash-lite",
            "gemini-3.1-flash-lite",
            "gemini-4-hydrogen",
            "gemini-4-neon",
        )
        models = [self.settings.gemini_chat_model]
        for fallback_model in fallback_pool:
            if fallback_model not in models:
                models.append(fallback_model)
        return models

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
        history = self._build_turn_history(
            user_text=user_text,
            recent_messages=recent_messages,
            image_base64=image_base64,
            image_mime_type=image_mime_type,
            audio_base64=audio_base64,
            audio_mime_type=audio_mime_type,
        )
        candidate_models = self._candidate_models()

        last_exc: Exception | None = None
        for idx, model_name in enumerate(candidate_models):
            turn_history = list(history)
            gen_cfg: dict[str, Any] = {
                "thinking_level": "low",
                "max_output_tokens": 900,
            }
            t0 = time.monotonic()
            try:
                interaction = self.client.interactions.create(
                    model=model_name,
                    store=False,
                    system_instruction=system_instruction,
                    input=turn_history,
                    tools=VIRTUAL_MUM_TOOLS,
                    generation_config=gen_cfg,
                )

                for _ in range(4):
                    steps = getattr(interaction, "steps", None) or []
                    function_calls = [
                        s for s in steps if getattr(s, "type", None) == "function_call"
                    ]
                    if not function_calls:
                        break

                    for step in steps:
                        turn_history.append(step.model_dump(exclude_none=True))

                    for fc_step in function_calls:
                        args = dict(getattr(fc_step, "arguments", None) or {})
                        tool_result = tool_executor(fc_step.name, args)
                        turn_history.append(
                            {
                                "type": "function_result",
                                "name": fc_step.name,
                                "call_id": fc_step.id,
                                "result": [
                                    {
                                        "type": "text",
                                        "text": json.dumps(tool_result, ensure_ascii=False),
                                    }
                                ],
                            }
                        )

                    interaction = self.client.interactions.create(
                        model=model_name,
                        store=False,
                        system_instruction=system_instruction,
                        input=turn_history,
                        tools=VIRTUAL_MUM_TOOLS,
                        generation_config=gen_cfg,
                    )

                logger = getattr(self, "event_logger", None)
                if logger is not None:
                    elapsed = int((time.monotonic() - t0) * 1000)
                    try:
                        logger("chat", model_name, idx > 0, elapsed)
                    except Exception:
                        pass
                return (getattr(interaction, "output_text", None) or "").strip()
            except Exception as exc:
                last_exc = exc
                err_str = str(exc).lower()
                if any(
                    marker in err_str
                    for marker in ("503", "429", "high demand", "service_unavailable", "unavailable", "timeout", "timed out")
                ):
                    if idx + 1 < len(candidate_models):
                        time.sleep(0.5)
                    continue
                raise

        if last_exc is not None:
            raise last_exc
        return ""

    def run_chat_turn_stream(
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
    ) -> Iterator[str]:
        """Stream assistant text chunks incrementally while executing requested tool calls."""
        history = self._build_turn_history(
            user_text=user_text,
            recent_messages=recent_messages,
            image_base64=image_base64,
            image_mime_type=image_mime_type,
            audio_base64=audio_base64,
            audio_mime_type=audio_mime_type,
        )
        candidate_models = self._candidate_models()
        last_exc: Exception | None = None

        for idx, model_name in enumerate(candidate_models):
            turn_history = list(history)
            gen_cfg: dict[str, Any] = {
                "thinking_level": "low",
                "max_output_tokens": 900,
            }
            t0 = time.monotonic()
            emitted_any = False
            try:
                for _ in range(4):
                    stream = self.client.interactions.create(
                        model=model_name,
                        store=False,
                        system_instruction=system_instruction,
                        input=turn_history,
                        tools=VIRTUAL_MUM_TOOLS,
                        generation_config=gen_cfg,
                        stream=True,
                    )
                    step_meta: dict[int, dict[str, Any]] = {}
                    arg_buffers: dict[int, str] = {}
                    thought_sigs: dict[int, str] = {}
                    function_calls: list[dict[str, Any]] = []

                    for ev in stream:
                        et = getattr(ev, "event_type", None)
                        if et == "step.start":
                            step = getattr(ev, "step", None)
                            if step is not None:
                                step_meta[int(getattr(ev, "index", 0))] = step.model_dump(
                                    exclude_none=True
                                )
                        elif et == "step.delta":
                            s_idx = int(getattr(ev, "index", 0))
                            delta = getattr(ev, "delta", None)
                            dtype = getattr(delta, "type", None) if delta else None
                            if dtype == "text":
                                chunk = getattr(delta, "text", None) or ""
                                if chunk:
                                    emitted_any = True
                                    yield chunk
                            elif dtype == "arguments_delta":
                                arg_buffers[s_idx] = arg_buffers.get(s_idx, "") + (
                                    getattr(delta, "arguments", None) or ""
                                )
                            elif dtype == "thought_signature":
                                sig = getattr(delta, "signature", None)
                                if sig:
                                    thought_sigs[s_idx] = sig
                        elif et == "step.stop":
                            s_idx = int(getattr(ev, "index", 0))
                            meta = step_meta.get(s_idx)
                            if not meta:
                                continue
                            if meta.get("type") == "thought":
                                if s_idx in thought_sigs:
                                    meta["signature"] = thought_sigs[s_idx]
                                turn_history.append(meta)
                            elif meta.get("type") == "function_call":
                                raw_args = arg_buffers.get(s_idx, "")
                                try:
                                    parsed_args = (
                                        json.loads(raw_args)
                                        if raw_args.strip()
                                        else dict(meta.get("arguments") or {})
                                    )
                                except Exception:
                                    parsed_args = {}
                                meta["arguments"] = parsed_args
                                turn_history.append(meta)
                                function_calls.append(meta)

                    if not function_calls:
                        logger = getattr(self, "event_logger", None)
                        if logger is not None:
                            elapsed = int((time.monotonic() - t0) * 1000)
                            try:
                                logger("chat_stream", model_name, idx > 0, elapsed)
                            except Exception:
                                pass
                        return

                    for fc in function_calls:
                        tool_result = tool_executor(
                            str(fc.get("name", "")),
                            dict(fc.get("arguments") or {}),
                        )
                        turn_history.append(
                            {
                                "type": "function_result",
                                "name": fc.get("name"),
                                "call_id": fc.get("id"),
                                "result": [
                                    {
                                        "type": "text",
                                        "text": json.dumps(tool_result, ensure_ascii=False),
                                    }
                                ],
                            }
                        )
                return
            except Exception as exc:
                if emitted_any:
                    raise
                last_exc = exc
                err_str = str(exc).lower()
                if any(
                    marker in err_str
                    for marker in ("503", "429", "high demand", "service_unavailable", "unavailable", "timeout", "timed out")
                ):
                    if idx + 1 < len(candidate_models):
                        time.sleep(0.3)
                    continue
                raise

        if last_exc is not None:
            raise last_exc

    def evolve_persona_and_memories(
        self,
        *,
        current_traits: dict[str, Any],
        user_text: str,
        assistant_reply: str,
        reminder_stats: dict[str, int],
    ) -> dict[str, Any]:
        analysis_prompt = (
            "Analyze this single interaction turn and suggest small, bounded personality adjustments "
            "(each delta must be -1, 0, or +1) plus any durable personal facts worth remembering.\n\n"
            f"Current persona traits: {json.dumps(current_traits, ensure_ascii=False)}\n"
            f"User reminder stats: {json.dumps(reminder_stats)}\n"
            f"User message: {user_text}\n"
            f"Assistant reply: {assistant_reply}\n"
        )
        for model_name in ("gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-4-hydrogen"):
            try:
                interaction = self.client.interactions.create(
                    model=model_name,
                    store=False,
                    system_instruction=(
                        "You output strict JSON updates for an adaptive companion persona profile. "
                        "Be conservative: only shift humor or formality by -1 or +1 when clearly signaled. "
                        "In extracted_memories, ONLY include durable non-sensitive facts explicitly stated by the user in this turn; "
                        "NEVER invent facts, speculate about emotions, guess user gender from names, or extract sensitive health/medical diagnoses, therapy notes, or medication details."
                    ),
                    input=analysis_prompt,
                    response_format={
                        "type": "text",
                        "mime_type": "application/json",
                        "schema": _PERSONA_EVOLUTION_SCHEMA,
                    },
                )
                raw = getattr(interaction, "output_text", None) or "{}"
                return json.loads(raw)
            except Exception as exc:
                err_str = str(exc).lower()
                if any(
                    marker in err_str
                    for marker in ("503", "429", "high demand", "service_unavailable", "unavailable", "timeout", "timed out")
                ):
                    continue
                raise
        return {}

    def synthesize_speech(
        self,
        *,
        text: str,
        voice_gender: str = "female",
        baseline_role: str = "warm_companion",
        locale: str = "ar_eg",
    ) -> dict[str, str]:
        """Generate natural neural WAV audio in Arabic/English using Gemini 3.8 TTS voices."""
        clean = _clean_text_for_tts(text)
        if not clean:
            raise ValueError("Nothing speakable left after text normalization.")

        has_arabic = bool(re.search(r"[\u0600-\u06FF]", clean)) or locale.startswith("ar")
        gender_key = "male" if voice_gender == "male" else "female"
        voice_candidates = _TTS_VOICE_CATALOG[(has_arabic, gender_key)]
        style = _TTS_STYLE_BY_ROLE.get(baseline_role, _TTS_STYLE_BY_ROLE["warm_companion"])
        if has_arabic:
            style = f"{style}, natural Egyptian Arabic pronunciation"

        if getattr(self, "_tts_client", None) is None:
            self._tts_client = genai.Client(
                api_key=getattr(self, "_api_key", None)
                or self.settings.gemini_api_key
                or os.getenv("GEMINI_API_KEY", ""),
                http_options={
                    "api_version": "v1beta",
                    "httpx_client": _build_httpx_client(22.0),
                    "timeout": 22000,
                    "retry_options": {"attempts": 1},
                },
            )
        tts_client = self._tts_client
        tts_models = ("gemini-3.8-flash-lite-tts", "gemini-3.8-flash-tts")
        last_exc: Exception | None = None

        for idx, model_name in enumerate(tts_models):
            for voice_id in voice_candidates:
                t0 = time.monotonic()
                try:
                    interaction = tts_client.interactions.create(
                        model=model_name,
                        input=[
                            {
                                "type": "user_input",
                                "content": [
                                    {
                                        "type": "text",
                                        "text": clean,
                                        "annotations": [
                                            {"type": "speech_metadata", "style": style}
                                        ],
                                    }
                                ],
                            }
                        ],
                        response_format={"type": "audio"},
                        generation_config={"speech_config": [{"voice": voice_id}]},
                    )
                    output_audio = getattr(interaction, "output_audio", None)
                    audio_b64 = getattr(output_audio, "data", None) if output_audio else None
                    if not audio_b64:
                        raise RuntimeError("Empty audio returned from Gemini TTS")
                    mime = getattr(output_audio, "mime_type", None) or "audio/wav"
                    logger = getattr(self, "event_logger", None)
                    if logger is not None:
                        elapsed = int((time.monotonic() - t0) * 1000)
                        try:
                            logger("tts", model_name, idx > 0, elapsed)
                        except Exception:
                            pass
                    return {
                        "audio_base64": str(audio_b64),
                        "mime_type": str(mime),
                        "voice_id": voice_id,
                        "model": model_name,
                    }
                except Exception as exc:
                    last_exc = exc
                    err_str = str(exc).lower()
                    if any(
                        m in err_str
                        for m in ("503", "429", "unavailable", "not found", "voice", "timeout", "timed out")
                    ):
                        continue
                    raise

        if last_exc is not None:
            raise last_exc
        raise RuntimeError("TTS synthesis failed")


def apply_bounded_persona_update(
    current_traits: dict[str, Any], update_payload: dict[str, Any]
) -> dict[str, Any]:
    """Clamp personality changes to +-1 per turn so persona evolves smoothly without abrupt drift."""
    updated = dict(current_traits)
    humor_delta = max(-1, min(1, int(update_payload.get("humor_delta", 0))))
    formality_delta = max(-1, min(1, int(update_payload.get("formality_delta", 0))))

    updated["humor_level"] = max(
        1, min(5, int(updated.get("humor_level", 2)) + humor_delta)
    )
    updated["formality_level"] = max(
        1, min(5, int(updated.get("formality_level", 2)) + formality_delta)
    )

    if update_payload.get("response_length") in {"concise", "balanced", "detailed"}:
        updated["response_length"] = update_payload["response_length"]
    if update_payload.get("encouragement_style") in {
        "gentle_practical",
        "playful_upbeat",
        "calm_direct",
        "tough_love_roast",
    }:
        updated["encouragement_style"] = update_payload["encouragement_style"]
    if update_payload.get("preferred_language"):
        updated["preferred_language"] = str(update_payload["preferred_language"])[:20]

    conf = float(updated.get("confidence_score", 0.35))
    updated["confidence_score"] = round(min(0.98, conf + 0.05), 2)
    return updated
