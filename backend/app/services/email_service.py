"""Gmail SMTP notification service for Virtual Mum reminders and alerts."""

from email.message import EmailMessage
import html
import re
import smtplib
from typing import Any, Protocol

from ..config import Settings

_EMAIL_RE = re.compile(r"^[^@\s\r\n]+@[^@\s\r\n]+\.[^@\s\r\n]+$")


def is_valid_email(value: str | None) -> bool:
    """Validate basic single-line email syntax to guard against header injection."""
    if not value:
        return False
    return bool(_EMAIL_RE.match(value.strip()))


class EmailTransportProtocol(Protocol):
    """Protocol for sending formatted emails (injectable for unit tests)."""

    def send(
        self,
        *,
        sender_email: str,
        app_password: str,
        recipient_email: str,
        subject: str,
        text_body: str,
        html_body: str,
    ) -> None:
        """Deliver an email message."""


class GmailSmtpTransport:
    """Delivers email via Gmail STARTTLS SMTP on port 587."""

    def send(
        self,
        *,
        sender_email: str,
        app_password: str,
        recipient_email: str,
        subject: str,
        text_body: str,
        html_body: str,
    ) -> None:
        msg = EmailMessage()
        msg["Subject"] = subject.replace("\r", " ").replace("\n", " ")
        msg["From"] = f"Virtual Mum <{sender_email}>"
        msg["To"] = recipient_email
        msg.set_content(text_body)
        msg.add_alternative(html_body, subtype="html")

        with smtplib.SMTP("smtp.gmail.com", 587, timeout=12) as server:
            server.ehlo()
            server.starttls()
            server.ehlo()
            server.login(sender_email, app_password)
            server.send_message(msg)


class EmailService:
    """Coordinates Gmail reminder formatting and delivery with safe error handling."""

    def __init__(
        self,
        settings: Settings,
        transport: EmailTransportProtocol | None = None,
    ) -> None:
        self.settings = settings
        self.transport: EmailTransportProtocol = transport or GmailSmtpTransport()

    def send_reminder_email(
        self,
        *,
        user: dict[str, Any],
        reminder: dict[str, Any],
        app_url: str = "https://virtual-mum.vercel.app",
        is_manual_nudge: bool = False,
    ) -> dict[str, Any]:
        """Send a styled Gmail reminder notification when recipient and SMTP are configured."""
        recipient = (user.get("notification_email") or user.get("email") or "").strip()
        if not is_valid_email(recipient):
            return {"sent": False, "reason": "missing_or_invalid_recipient", "recipient": None}
        if not self.settings.gmail_smtp_configured:
            return {"sent": False, "reason": "gmail_not_configured", "recipient": recipient}

        name = (user.get("display_name") or "صديقي").strip()
        title = (reminder.get("title") or "مهمة").strip()
        notes = (reminder.get("notes") or "").strip()
        due_at = (reminder.get("due_at") or "").strip()
        is_roast = user.get("baseline_role") == "roasting_mum"

        if is_roast:
            subject = f"🔥 اصحى يا {name}! تذكير من Virtual Mum: {title}"
            lead = (
                "قوم يلا بلاش كسل — الوقت بيجري والمهمة دي مستنياك دلوقتي:"
                if is_manual_nudge
                else "سجلت لك التذكير ده ومش هسيبك تنساه المرة دي:"
            )
        else:
            subject = f"⏰ تذكير من Virtual Mum: {title}"
            lead = (
                f"أهلاً {name} ❤️ ده تنبيه سريع بخصوص مهمتك الحالية:"
                if is_manual_nudge
                else f"أهلاً {name} ❤️ حفظت لك التذكير الجديد ده في جدولك:"
            )

        raw_url = (self.settings.public_app_url or app_url).strip() or app_url
        clean_app_url = raw_url if raw_url.rstrip("/").endswith("/app") else f"{raw_url.rstrip('/')}/app/"
        text_lines = [
            lead,
            "",
            f"المهمة: {title}",
            f"الموعد: {due_at or 'قريباً'}",
        ]
        if notes:
            text_lines.append(f"ملاحظات: {notes}")
        text_lines.extend(["", f"افتح Virtual Mum لمتابعة المهمة (Done / Pass / Snooze): {clean_app_url}"])

        safe_lead = html.escape(lead)
        safe_title = html.escape(title)
        safe_due = html.escape(due_at or "قريباً")
        safe_notes = html.escape(notes)
        safe_url = html.escape(clean_app_url, quote=True)
        notes_block = (
            f"<p style='margin:8px 0;color:#cbd5e1'><strong>ملاحظات:</strong> {safe_notes}</p>"
            if notes
            else ""
        )
        html_body = (
            "<div dir='rtl' style='font-family:Arial,sans-serif;background:#0f172a;color:#f8fafc;padding:24px;border-radius:14px;max-width:540px'>"
            "<h2 style='color:#fb7185;margin-top:0'>Virtual Mum ❤️</h2>"
            f"<p style='font-size:15px;line-height:1.6'>{safe_lead}</p>"
            "<div style='background:#1e293b;padding:16px;border-radius:10px;margin:16px 0;border-right:4px solid #2dd4bf'>"
            f"<div style='font-size:18px;font-weight:700;color:#f8fafc'>{safe_title}</div>"
            f"<p style='margin:8px 0;color:#94a3b8'><strong>الموعد:</strong> {safe_due}</p>"
            f"{notes_block}"
            "</div>"
            f"<a href='{safe_url}' style='display:inline-block;background:#fb7185;color:#0f172a;font-weight:700;padding:10px 18px;border-radius:8px;text-decoration:none'>فتح التطبيق الآن</a>"
            "</div>"
        )

        return self._dispatch(
            recipient=recipient,
            subject=subject,
            text_body="\n".join(text_lines),
            html_body=html_body,
        )

    def send_test_email(
        self,
        *,
        user: dict[str, Any],
        app_url: str = "https://virtual-mum.vercel.app",
    ) -> dict[str, Any]:
        """Verify Gmail SMTP delivery for a user's configured notification email."""
        recipient = (user.get("notification_email") or user.get("email") or "").strip()
        if not is_valid_email(recipient):
            return {"sent": False, "reason": "missing_or_invalid_recipient", "recipient": None}
        if not self.settings.gmail_smtp_configured:
            return {"sent": False, "reason": "gmail_not_configured", "recipient": recipient}

        name = (user.get("display_name") or "صديقي").strip()
        raw_url = (self.settings.public_app_url or app_url).strip() or app_url
        clean_app_url = raw_url if raw_url.rstrip("/").endswith("/app") else f"{raw_url.rstrip('/')}/app/"
        subject = "✅ تفعيل إشعارات Gmail من Virtual Mum"
        text_body = (
            f"أهلاً {name}!\n"
            "تم ربط إشعارات Gmail بنجاح مع حسابك في Virtual Mum. "
            "من الآن ستصلك تذكيراتك هنا على بريدك.\n"
            f"الرابط الدائم: {clean_app_url}"
        )
        html_body = (
            "<div dir='rtl' style='font-family:Arial,sans-serif;background:#0f172a;color:#f8fafc;padding:24px;border-radius:14px;max-width:540px'>"
            "<h2 style='color:#2dd4bf;margin-top:0'>تم تفعيل إشعارات Gmail ✅</h2>"
            f"<p style='font-size:15px;line-height:1.6'>أهلاً {html.escape(name)}! "
            "إيميلات تذكيرات Virtual Mum أصبحت مربوطة بهذا البريد بنجاح.</p>"
            f"<a href='{html.escape(clean_app_url, quote=True)}' style='display:inline-block;background:#fb7185;color:#0f172a;font-weight:700;padding:10px 18px;border-radius:8px;text-decoration:none'>العودة إلى Virtual Mum</a>"
            "</div>"
        )
        return self._dispatch(
            recipient=recipient,
            subject=subject,
            text_body=text_body,
            html_body=html_body,
        )

    def _dispatch(
        self,
        *,
        recipient: str,
        subject: str,
        text_body: str,
        html_body: str,
    ) -> dict[str, Any]:
        try:
            self.transport.send(
                sender_email=self.settings.effective_gmail_sender,
                app_password=self.settings.effective_gmail_app_password,
                recipient_email=recipient,
                subject=subject,
                text_body=text_body,
                html_body=html_body,
            )
            return {"sent": True, "reason": "sent", "recipient": recipient}
        except Exception as exc:
            return {"sent": False, "reason": f"smtp_error: {exc}", "recipient": recipient}
