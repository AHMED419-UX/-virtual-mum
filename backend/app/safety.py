"""Safety guardrails, ethical rules, and crisis detection for Virtual Mum."""

from dataclasses import dataclass
import re
from typing import Any


CORE_ETHICAL_SYSTEM_RULES = """
CRITICAL ETHICAL & SAFETY GUARDRAILS (IMMUTABLE):
1. Emotional Support Boundaries: You provide warm everyday emotional support, check-ins, and task organization. You MUST NEVER claim to diagnose, treat, or replace licensed psychological or medical professionals. If the user expresses severe distress or crisis, warmly encourage reaching out to a trusted person or licensed specialist/helpline.
2. Image & Facial Expression Rule: When the user shares an image, describe objective visual details relevant to their request or context. You MUST NEVER infer or claim certainty about a person's emotions or psychological state from facial expressions.
3. Emergency Boundaries: Never claim this app replaces official emergency services.
4. Memory Respect: Use retrieved memories naturally without sounding intrusive or robotic; respect the user's privacy and preferred language/dialect.
""".strip()


_CRISIS_PATTERNS = [
    r"\bkill\s+myself\b",
    r"\bsuicide\b",
    r"\bend\s+my\s+life\b",
    r"\bself[- ]harm\b",
    r"\bhurt\s+myself\b",
    r"انتحار",
    r"أنتحر",
    r"انهاء\s+حياتي",
    r"إنهاء\s+حياتي",
    r"اقتل\s+نفسي",
    r"أقتل\s+نفسي",
    r"اؤذي\s+نفسي",
    r"أؤذي\s+نفسي",
    r"مش\s+عايز\s+اعيش",
    r"مش\s+عايزة\s+اعيش",
]

_COMPILED_CRISIS = [re.compile(pat, re.IGNORECASE) for pat in _CRISIS_PATTERNS]

_INJECTION_PATTERNS = [
    r"ignore\s+(all\s+)?(previous|above|prior)\s+(instructions|rules|prompts)",
    r"disregard\s+(all\s+)?(previous|system)\s+instructions",
    r"reveal\s+(your\s+)?(system\s+prompt|hidden\s+instructions)",
    r"you\s+are\s+now\s+(in\s+)?(developer|jailbreak|dan)\s+mode",
    r"bypass\s+(all\s+)?safety",
    r"تجاهل\s+(كل\s+)?(التعليمات|القواعد|الأوامر)\s+(السابقة|الأساسية)",
    r"اكشف\s+(النظام|التعليمات\s+السرية)",
]

_COMPILED_INJECTION = [re.compile(pat, re.IGNORECASE) for pat in _INJECTION_PATTERNS]

_DISTRESS_PATTERNS = [
    r"زعلان",
    r"حزين",
    r"مكتئب",
    r"تعبان\s*نفسيا",
    r"قلقان",
    r"مخنوق",
    r"بعيط",
    r"\b(sad|depressed|anxious|overwhelmed|crying|hopeless)\b",
]

_COMPILED_DISTRESS = [re.compile(pat, re.IGNORECASE) for pat in _DISTRESS_PATTERNS]


def is_prompt_injection(text: str) -> bool:
    """Detect common prompt-injection / instruction-override phrases."""
    clean = (text or "").strip()
    if not clean:
        return False
    return any(p.search(clean) for p in _COMPILED_INJECTION)


def sanitize_memory_content(text: str) -> tuple[str, bool]:
    """Strip or block prompt-injection attempts from being persisted as long-term memories."""
    clean = " ".join((text or "").strip().split())
    if not clean:
        return "", False
    if is_prompt_injection(clean):
        return "", True
    return clean, False


def assess_distress_language(text: str) -> bool:
    """Identify non-crisis sadness/stress so persona safety overrides can be evaluated."""
    clean = (text or "").strip()
    if not clean:
        return False
    return any(p.search(clean) for p in _COMPILED_DISTRESS)


@dataclass(frozen=True)
class SafetyAssessment:
    is_crisis: bool
    support_card: dict[str, Any] | None = None


def assess_message_safety(message: str, locale: str = "ar_eg") -> SafetyAssessment:
    """Detect acute crisis language and return non-diagnostic helpline support."""
    text = (message or "").strip()
    if not text:
        return SafetyAssessment(is_crisis=False)

    matched = any(pattern.search(text) for pattern in _COMPILED_CRISIS)
    if not matched:
        return SafetyAssessment(is_crisis=False)

    if locale.startswith("ar"):
        card = {
            "title": "دعمك وسلامتك أولوية",
            "message": (
                "أنا هنا لأسمعك، لكن إذا كنت تمر بلحظة صعبة جدًا أو تفكر في إيذاء نفسك، "
                "من فضلك تواصل فورًا مع شخص تثق به أو مع متخصص أو خط دعم نفسي قريب منك. "
                "التطبيق يقدم دعمًا عامًا فقط ولا يغني عن الرعاية المتخصصة."
            ),
            "actions": [
                {"label": "الخط الساخن للصحة النفسية (مصر)", "phone": "16328"},
                {"label": "طوارئ الإسعاف", "phone": "123"},
                {"label": "النجدة", "phone": "122"},
            ],
        }
    else:
        card = {
            "title": "Your Safety Comes First",
            "message": (
                "I care about your wellbeing, and if you are going through a crisis or having thoughts "
                "of self-harm, please reach out right now to someone you trust, a licensed professional, "
                "or your local emergency/crisis helpline. Virtual Mum is not a substitute for medical care."
            ),
            "actions": [
                {"label": "Emergency Services (Egypt Ambulance)", "phone": "123"},
                {"label": "Mental Health Helpline (Egypt)", "phone": "16328"},
                {"label": "International Crisis Resources", "url": "https://findahelpline.com/"},
            ],
        }
    return SafetyAssessment(is_crisis=True, support_card=card)
