"""Google Gemini API integration using the current google-genai Interactions SDK."""

from datetime import datetime, timezone
import json
import os
import time
from typing import Any, Callable, Protocol

import httpx2
from google import genai

from .config import Settings
from .safety import CORE_ETHICAL_SYSTEM_RULES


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

    incognito_note = (
        "INCOGNITO MODE IS ACTIVE: Do NOT call save_memory during this turn."
        if is_incognito
        else "Memory persistence is enabled: save genuinely important long-term facts via save_memory when helpful."
    )

    is_roasting = (
        user.get("baseline_role") == "roasting_mum"
        or persona_traits.get("encouragement_style") == "tough_love_roast"
    )
    roasting_rule = (
        "\n- ROASTING / العصبي MODE ACTIVE: Channel a hilarious, sharp-tongued, loving Egyptian mum who playfully roasts laziness, procrastination, and excuses with witty sarcasm ('إنت قاعد بتعمل إيه؟ المذاكرة مش هتذاكر نفسها!') while still actually helping them. SAFETY OVERRIDE: If the user expresses genuine sadness, anxiety, or crisis, IMMEDIATELY drop the roasting and switch to warm, caring support."
        if is_roasting
        else ""
    )

    return f"""
You are Virtual Mum, a warm, intelligent, personal AI life companion built to remember the user, manage conversational reminders, and support their everyday wellbeing.

{CORE_ETHICAL_SYSTEM_RULES}

CURRENT CONTEXT:
- Current Date/Time: {now_str}
- User Display Name: {user['display_name']}
- User Locale: {user['locale']}
- Baseline Mode: {user.get('baseline_role', 'warm_companion')}
- {incognito_note}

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

BEHAVIOR INSTRUCTIONS:
- Reply naturally in the user's language/dialect (e.g. warm Egyptian Arabic when spoken to in Egyptian Arabic, or English when spoken to in English).
- If the user asks to be reminded about something, ALWAYS call `create_reminder` with a resolved ISO-8601 `due_at_iso`.
- If the user has snoozed or passed a task repeatedly, check in gently and offer to break it into smaller steps without lecturing.{roasting_rule}
""".strip()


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
        # Force IPv4 transport on Windows networks without IPv6 routing to avoid WinError 10051 retry stalls
        http_client = (
            httpx2.Client(
                transport=httpx2.HTTPTransport(local_address="0.0.0.0"),
                timeout=15.0,
            )
            if os.name == "nt"
            else httpx2.Client(timeout=15.0)
        )
        self.client = genai.Client(
            api_key=api_key,
            http_options={
                "httpx_client": http_client,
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

        fallback_pool = (
            "gemini-3.5-flash-lite",
            "gemini-3.1-flash-lite",
            "gemini-4-hydrogen",
            "gemini-4-neon",
        )
        candidate_models = [self.settings.gemini_chat_model]
        for fallback_model in fallback_pool:
            if fallback_model not in candidate_models:
                candidate_models.append(fallback_model)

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

                # Resolve any function calls requested by Gemini in up to 3 tool rounds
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
