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
    """Return addressing grammar for the user and companion voice self-reference."""
    if user_gender == "male":
        addr = "User Gender: Male — always address in Arabic masculine forms (أنتَ، عامل إيه، يا بطل، ذاكرت)."
    elif user_gender == "female":
        addr = "User Gender: Female — always address in Arabic feminine forms (أنتِ، عاملة إيه، يا بطلة، ذاكرتي)."
    else:
        addr = "User Gender: Unspecified — keep addressing naturally without assuming gender unless clear."

    if voice_gender == "male":
        persona = "Companion Voice: Male — speak naturally in the companion voice using masculine self-reference in Arabic (أنا معاك، متابع معاك)."
    else:
        persona = "Companion Voice: Female — speak naturally in the Virtual Mum voice using feminine self-reference in Arabic (أنا موجودة معاك، فاكراك)."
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
        "name": "create_reminder",
        "description": (
            "Create and schedule a reminder for the user when they ask to be reminded "
            "about a task, study session, appointment, medication, or errand."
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
                        "Target date and time in ISO-8601 format (e.g. 2026-12-11T20:00:00+02:00). "
                        "Resolve relative times like 'tomorrow at 8pm' using the current timestamp in system context."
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
        "name": "save_memory",
        "description": (
            "Save an important long-term fact about the user (preferences, goals, habits, "
            "routines, interests, important dates). Do NOT call during incognito conversations."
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
                    "description": "Concise factual statement to remember about the user.",
                },
                "importance": {
                    "type": "integer",
                    "description": "Importance score from 1 (minor) to 5 (core life goal/identity).",
                },
            },
            "required": ["category", "content", "importance"],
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
    notifications_ready: bool = True,
    is_incognito: bool,
    client_time_iso: str | None = None,
) -> str:
    """Assemble the interaction-scoped system prompt with rules, persona, memories, and reminders."""
    now_str = client_time_iso or datetime.now(timezone.utc).isoformat()
    memory_lines = "\n".join(
        f"- [{m['category']}] {m['content']}" for m in memories
    ) or "- No saved memories retrieved for this turn."
    reminder_lines = "\n".join(
        f"- {r['title']} (status={r['status']}, due={r['due_at']}, snoozes={r['snooze_count']}, passes={r['pass_count']})"
        for r in pending_reminders[:8]
    ) or "- No pending reminders."
    daily_plan_lines = "\n".join(
        f"- [{'DONE' if item.get('is_done') else 'TODO'}] ({item.get('category', 'عام')}) {item.get('details', '')}"
        + (
            f" | remind at {item['remind_at_time']}"
            if item.get("remind_enabled") and item.get("remind_at_time")
            else ""
        )
        for item in (daily_plan_items or [])[:12]
    ) or "- No daily list details set for today yet."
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
        prayer_lines = f"- City: {city}\n- {next_str}\n- Today's Times: {p_times}"
    else:
        prayer_lines = "- Prayer schedule not loaded."

    incognito_note = (
        "INCOGNITO MODE IS ACTIVE: Do NOT call save_memory during this turn."
        if is_incognito
        else "Memory persistence is enabled: save genuinely important long-term facts via save_memory when helpful."
    )
    notif_status_note = (
        "Notifications Ready: YES (device push or email notifications are active)."
        if notifications_ready
        else (
            "Notifications Ready: NO (browser/device notification permission is NOT enabled yet). "
            "Do NOT promise 'هفكرك بالضبط' or guarantee an alert will ring; instead say clearly after saving a reminder: "
            "'حفظت لك التذكير. فعّل الإشعارات عشان يوصلك التنبيه في موعده.'"
        )
    )

    is_roasting = (
        user.get("baseline_role") == "roasting_mum"
        or persona_traits.get("encouragement_style") == "tough_love_roast"
    )
    roasting_rule = (
        "\n- ROASTING / العصبي MODE ACTIVE: Channel a hilarious, sharp-tongued, loving companion who playfully roasts laziness, procrastination, and excuses with witty sarcasm ('إنت قاعد بتعمل إيه؟ المذاكرة مش هتذاكر نفسها!') while still actually helping them. SAFETY OVERRIDE: If the user expresses genuine sadness, anxiety, or crisis, IMMEDIATELY drop the roasting and switch to warm, caring support."
        if is_roasting
        else ""
    )
    age_guidance = _age_adaptation_guidance(user.get("age"))
    user_gender_rule, voice_persona_rule = _gender_adaptation_guidance(
        str(user.get("user_gender") or "unspecified"),
        str(user.get("voice_gender") or "female"),
    )

    return f"""
You are Virtual Mum, a warm, intelligent, personal AI life companion built to remember the user, manage conversational reminders, and support their everyday wellbeing.

{CORE_ETHICAL_SYSTEM_RULES}

CURRENT CONTEXT:
- Current Date/Time: {now_str}
- User Display Name: {user['display_name']}
- User Locale: {user['locale']}
- Baseline Mode: {user.get('baseline_role', 'warm_companion')}
- {age_guidance}
- {user_gender_rule}
- {voice_persona_rule}
- {incognito_note}
- {notif_status_note}

ADAPTIVE PERSONALITY PROFILE (follow this style naturally):
- Preferred Language/Dialect: {persona_traits.get('preferred_language', user['locale'])}
- Humor Level (1=serious, 5=playful): {persona_traits.get('humor_level', 2)}
- Formality Level (1=casual/friendly, 5=formal): {persona_traits.get('formality_level', 2)}
- Response Length: {persona_traits.get('response_length', 'balanced')}
- Encouragement Style: {persona_traits.get('encouragement_style', 'gentle_practical')}

RETRIEVED PERSONAL MEMORIES:
{memory_lines}

UPCOMING & ACTIVE REMINDERS:
{reminder_lines}

TODAY'S DETAILED DAILY LIST (user-curated tasks & subjects):
{daily_plan_lines}

TODAY'S PRAYER TIMES:
{prayer_lines}

BEHAVIOR INSTRUCTIONS:
- Reply naturally in the user's language/dialect (e.g. warm Egyptian Arabic when spoken to in Egyptian Arabic, or English when spoken to in English).
- NO RAW MARKDOWN SYMBOLS: Do NOT use **bold**, *italics*, ### headings, or complex markdown syntax. Write clean, warm conversational text with simple numbered steps (1. / 2.) when listing.
- BREVITY & OVERWHELM RULE: Keep replies concise and easy to read (2-5 short sentences). When the user says they are stressed, overwhelmed, tired, or can't start ("مضغوط" / "مش عارف أبدأ"), give ONLY 2 tiny, concrete steps completely inside the reply (so both steps appear immediately), then ask briefly if they want to continue.
- HONEST CAPABILITIES RULE: NEVER promise proactive check-ins or continuous live chatting while they work unless you actually saved a timed reminder with `create_reminder`. Even when saving a reminder, match the promise to `Notifications Ready`: if NO, tell them clearly to enable notifications ("حفظت لك التذكير. فعّل الإشعارات عشان يوصلك التنبيه في موعده") instead of promising you will alert them automatically.
- If the user asks to be reminded about something, ALWAYS call `create_reminder` with a full ISO-8601 `due_at_iso` INCLUDING the exact timezone offset from Current Date/Time (e.g. `2026-12-12T20:00:00+02:00`).
- CRITICAL HONESTY RULE: NEVER claim, state, or imply that a reminder was saved, created, or scheduled ("تم حفظ التذكير / سجلتهولك / هفكرك في ميعاده") UNLESS you actually invoked `create_reminder` and received `status='created'` in this exact turn. If you need clarification on date/time first, ask cleanly without claiming it was saved.
- If the user has snoozed or passed a task repeatedly, check in gently and offer to break it into smaller steps without lecturing.{roasting_rule}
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
            gen_cfg = (
                {"thinking_level": "low"}
                if model_name.startswith("gemini-4")
                else None
            )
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

                for _ in range(3):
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
            gen_cfg = (
                {"thinking_level": "low"}
                if model_name.startswith("gemini-4")
                else None
            )
            t0 = time.monotonic()
            emitted_any = False
            try:
                for _ in range(3):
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
                        "Be conservative: only shift humor or formality by -1 or +1 when clearly signaled."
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
