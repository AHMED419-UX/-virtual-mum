"""Real persistence layer supporting both SQLite (local) and PostgreSQL (cloud) with semantic vector search."""

from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
import json
import math
import sqlite3
import ssl
from typing import Any, Iterator, Mapping, Sequence
from urllib.parse import parse_qs, unquote, urlparse
import uuid


def utc_now_iso() -> str:
    """Return current UTC timestamp in ISO-8601 format."""
    return datetime.now(timezone.utc).isoformat()


def cosine_similarity(vec_a: list[float], vec_b: list[float]) -> float:
    """Compute cosine similarity between two equal-length float vectors."""
    if not vec_a or not vec_b or len(vec_a) != len(vec_b):
        return 0.0
    dot = sum(a * b for a, b in zip(vec_a, vec_b))
    norm_a = math.sqrt(sum(a * a for a in vec_a))
    norm_b = math.sqrt(sum(b * b for b in vec_b))
    if norm_a == 0.0 or norm_b == 0.0:
        return 0.0
    return dot / (norm_a * norm_b)


def _parse_postgres_url(database_url: str) -> dict[str, Any]:
    """Parse a postgresql:// or postgres:// URL into pg8000.dbapi.connect kwargs."""
    parsed = urlparse(database_url)
    query = parse_qs(parsed.query)
    sslmode = query.get("sslmode", [""])[0].lower()
    host = parsed.hostname or "localhost"
    use_ssl = sslmode not in {"disable", "allow"} and host not in {
        "localhost",
        "127.0.0.1",
    }
    kwargs: dict[str, Any] = {
        "user": unquote(parsed.username or ""),
        "password": unquote(parsed.password or ""),
        "host": host,
        "port": parsed.port or 5432,
        "database": parsed.path.lstrip("/") or "postgres",
        "timeout": 10,
    }
    if use_ssl:
        kwargs["ssl_context"] = ssl.create_default_context()
    return kwargs


class _CompatCursor:
    """Cursor wrapper returning dict rows uniformly across SQLite and PostgreSQL."""

    def __init__(self, raw_cursor: Any, is_postgres: bool) -> None:
        self._cur = raw_cursor
        self._is_postgres = is_postgres

    @property
    def rowcount(self) -> int:
        return int(getattr(self._cur, "rowcount", 0) or 0)

    def _to_dict(self, row: Any) -> dict[str, Any] | None:
        if row is None:
            return None
        if isinstance(row, sqlite3.Row):
            return dict(row)
        if isinstance(row, dict):
            return row
        cols = [col[0] for col in (self._cur.description or [])]
        return dict(zip(cols, row))

    def fetchone(self) -> dict[str, Any] | None:
        return self._to_dict(self._cur.fetchone())

    def fetchall(self) -> list[dict[str, Any]]:
        rows = self._cur.fetchall()
        return [d for r in rows if (d := self._to_dict(r)) is not None]


class _CompatConn:
    """Connection wrapper adapting ? placeholders to %s when running on PostgreSQL."""

    def __init__(self, raw_conn: Any, is_postgres: bool) -> None:
        self._conn = raw_conn
        self._is_postgres = is_postgres

    def execute(
        self, sql: str, params: Sequence[Any] = ()
    ) -> _CompatCursor:
        adapted_sql = sql.replace("?", "%s") if self._is_postgres else sql
        cur = self._conn.cursor()
        cur.execute(adapted_sql, tuple(params))
        return _CompatCursor(cur, self._is_postgres)


_SCHEMA_STATEMENTS: tuple[str, ...] = (
    """
    CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY,
        display_name TEXT NOT NULL,
        locale TEXT NOT NULL DEFAULT 'ar_eg',
        baseline_role TEXT NOT NULL DEFAULT 'warm_companion',
        radar_opt_in INTEGER NOT NULL DEFAULT 0,
        incognito_default INTEGER NOT NULL DEFAULT 0,
        location_consent INTEGER NOT NULL DEFAULT 0,
        email TEXT,
        google_sub TEXT,
        avatar_url TEXT,
        notification_email TEXT,
        email_notifications INTEGER NOT NULL DEFAULT 0,
        age_verified_18 INTEGER NOT NULL DEFAULT 0,
        radar_night_hide INTEGER NOT NULL DEFAULT 1,
        timezone_offset_minutes INTEGER NOT NULL DEFAULT 120,
        user_gender TEXT NOT NULL DEFAULT 'unspecified',
        age INTEGER,
        voice_gender TEXT NOT NULL DEFAULT 'female',
        guardian_consent INTEGER NOT NULL DEFAULT 0,
        terms_accepted_at TEXT,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS persona_profiles (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        baseline_role TEXT NOT NULL,
        traits_json TEXT NOT NULL,
        interaction_count INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS memories (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        category TEXT NOT NULL,
        content TEXT NOT NULL,
        importance INTEGER NOT NULL DEFAULT 3,
        embedding_json TEXT,
        user_verified INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS reminders (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        title TEXT NOT NULL,
        notes TEXT,
        due_at TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        snooze_count INTEGER NOT NULL DEFAULT 0,
        pass_count INTEGER NOT NULL DEFAULT 0,
        followup_sent INTEGER NOT NULL DEFAULT 0,
        email_sent_at TEXT,
        push_sent_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        media_type TEXT,
        is_incognito INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS emergency_contacts (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        contact_name TEXT NOT NULL,
        phone_number TEXT NOT NULL,
        relation TEXT,
        priority INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS sos_events (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        latitude DOUBLE PRECISION NOT NULL,
        longitude DOUBLE PRECISION NOT NULL,
        message TEXT NOT NULL,
        notified_contacts_json TEXT NOT NULL,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS radar_locations (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        latitude DOUBLE PRECISION NOT NULL,
        longitude DOUBLE PRECISION NOT NULL,
        current_goal TEXT,
        is_visible INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS friendships (
        id TEXT PRIMARY KEY,
        requester_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        addressee_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        status TEXT NOT NULL DEFAULT 'pending',
        share_exact_location INTEGER NOT NULL DEFAULT 0,
        location_expires_at TEXT,
        created_at TEXT NOT NULL,
        UNIQUE(requester_id, addressee_id)
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS shared_goals (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        title TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'study',
        completed INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS push_subscriptions (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        endpoint TEXT NOT NULL,
        p256dh TEXT NOT NULL,
        auth TEXT NOT NULL,
        user_agent TEXT,
        created_at TEXT NOT NULL,
        UNIQUE(user_id, endpoint)
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS user_blocks (
        id TEXT PRIMARY KEY,
        blocker_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        blocked_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        created_at TEXT NOT NULL,
        UNIQUE(blocker_id, blocked_id)
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS user_reports (
        id TEXT PRIMARY KEY,
        reporter_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        reported_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        reason TEXT NOT NULL,
        details TEXT,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS mood_logs (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        mood TEXT NOT NULL,
        energy INTEGER NOT NULL DEFAULT 3,
        note TEXT,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS habits (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        title TEXT NOT NULL,
        frequency TEXT NOT NULL DEFAULT 'daily',
        current_streak INTEGER NOT NULL DEFAULT 0,
        best_streak INTEGER NOT NULL DEFAULT 0,
        last_checkin_date TEXT,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS api_events (
        id TEXT PRIMARY KEY,
        event_type TEXT NOT NULL,
        model_name TEXT,
        used_fallback INTEGER NOT NULL DEFAULT 0,
        latency_ms INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS contact_messages (
        id TEXT PRIMARY KEY,
        user_id TEXT,
        name TEXT NOT NULL,
        email TEXT,
        category TEXT NOT NULL,
        message TEXT NOT NULL,
        created_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS daily_plan_items (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        plan_date TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'مذاكرة',
        details TEXT NOT NULL,
        remind_at_time TEXT,
        remind_enabled INTEGER NOT NULL DEFAULT 1,
        reminder_id TEXT,
        is_done INTEGER NOT NULL DEFAULT 0,
        position INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS daily_azkar_counts (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        plan_date TEXT NOT NULL,
        zekr_key TEXT NOT NULL,
        count INTEGER NOT NULL DEFAULT 0,
        target INTEGER NOT NULL DEFAULT 33,
        updated_at TEXT NOT NULL,
        UNIQUE(user_id, plan_date, zekr_key)
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS prayer_settings (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        city_name TEXT NOT NULL DEFAULT 'القاهرة',
        latitude DOUBLE PRECISION NOT NULL DEFAULT 30.0444,
        longitude DOUBLE PRECISION NOT NULL DEFAULT 31.2357,
        method TEXT NOT NULL DEFAULT 'egypt',
        notify_enabled INTEGER NOT NULL DEFAULT 0,
        lead_minutes INTEGER NOT NULL DEFAULT 0,
        enabled_prayers_json TEXT NOT NULL DEFAULT '["fajr","dhuhr","asr","maghrib","isha"]',
        updated_at TEXT NOT NULL
    )
    """,
)


class Database:
    """Unified SQLite / PostgreSQL database repository for Virtual Mum."""

    def __init__(self, db_path: str, database_url: str = "") -> None:
        self.db_path = db_path
        self.database_url = database_url.strip()
        self._is_postgres = self.database_url.startswith(
            ("postgres://", "postgresql://")
        )
        self._init_schema()

    @property
    def backend_name(self) -> str:
        return "postgres" if self._is_postgres else "sqlite"

    @contextmanager
    def _conn(self) -> Iterator[_CompatConn]:
        if self._is_postgres:
            import pg8000.dbapi

            raw_conn = pg8000.dbapi.connect(**_parse_postgres_url(self.database_url))
        else:
            raw_conn = sqlite3.connect(self.db_path, check_same_thread=False)
            raw_conn.row_factory = sqlite3.Row
            raw_conn.execute("PRAGMA foreign_keys = ON;")
        wrapped = _CompatConn(raw_conn, self._is_postgres)
        try:
            yield wrapped
            raw_conn.commit()
        except Exception:
            try:
                raw_conn.rollback()
            except Exception:
                pass
            raise
        finally:
            raw_conn.close()

    def _init_schema(self) -> None:
        with self._conn() as conn:
            for ddl in _SCHEMA_STATEMENTS:
                conn.execute(ddl)
            self._ensure_column_migrations(conn)

    def _ensure_column_migrations(self, conn: _CompatConn) -> None:
        """Idempotently add newer columns onto pre-existing SQLite or Postgres tables."""
        migrations: tuple[tuple[str, str, str], ...] = (
            ("users", "email", "TEXT"),
            ("users", "google_sub", "TEXT"),
            ("users", "avatar_url", "TEXT"),
            ("users", "notification_email", "TEXT"),
            ("users", "email_notifications", "INTEGER NOT NULL DEFAULT 0"),
            ("users", "age_verified_18", "INTEGER NOT NULL DEFAULT 0"),
            ("users", "radar_night_hide", "INTEGER NOT NULL DEFAULT 1"),
            ("users", "timezone_offset_minutes", "INTEGER NOT NULL DEFAULT 120"),
            ("users", "user_gender", "TEXT NOT NULL DEFAULT 'unspecified'"),
            ("users", "age", "INTEGER"),
            ("users", "voice_gender", "TEXT NOT NULL DEFAULT 'female'"),
            ("users", "guardian_consent", "INTEGER NOT NULL DEFAULT 0"),
            ("users", "terms_accepted_at", "TEXT"),
            ("reminders", "email_sent_at", "TEXT"),
            ("reminders", "push_sent_at", "TEXT"),
            ("reminders", "source_tag", "TEXT"),
        )
        if self._is_postgres:
            for table, column, ddl_type in migrations:
                conn.execute(
                    f"ALTER TABLE {table} ADD COLUMN IF NOT EXISTS {column} {ddl_type}"
                )
        else:
            existing_by_table: dict[str, set[str]] = {}
            for table, column, ddl_type in migrations:
                cols = existing_by_table.get(table)
                if cols is None:
                    rows = conn.execute(f"PRAGMA table_info({table})").fetchall()
                    cols = {str(r["name"]) for r in rows}
                    existing_by_table[table] = cols
                if column not in cols:
                    conn.execute(
                        f"ALTER TABLE {table} ADD COLUMN {column} {ddl_type}"
                    )
                    cols.add(column)
        conn.execute(
            "CREATE UNIQUE INDEX IF NOT EXISTS idx_users_google_sub "
            "ON users(google_sub) WHERE google_sub IS NOT NULL"
        )
        conn.execute("CREATE INDEX IF NOT EXISTS idx_users_email ON users(email)")

    @staticmethod
    def _default_traits(baseline_role: str, locale: str) -> dict[str, Any]:
        presets = {
            "warm_companion": {
                "preferred_language": locale,
                "humor_level": 2,
                "formality_level": 2,
                "response_length": "balanced",
                "encouragement_style": "gentle_practical",
                "check_in_frequency": "medium",
                "confidence_score": 0.35,
            },
            "encouraging_friend": {
                "preferred_language": locale,
                "humor_level": 4,
                "formality_level": 1,
                "response_length": "balanced",
                "encouragement_style": "playful_upbeat",
                "check_in_frequency": "high",
                "confidence_score": 0.35,
            },
            "calm_organizer": {
                "preferred_language": locale,
                "humor_level": 1,
                "formality_level": 3,
                "response_length": "concise",
                "encouragement_style": "calm_direct",
                "check_in_frequency": "low",
                "confidence_score": 0.35,
            },
            "roasting_mum": {
                "preferred_language": locale,
                "humor_level": 5,
                "formality_level": 1,
                "response_length": "concise",
                "encouragement_style": "tough_love_roast",
                "check_in_frequency": "high",
                "confidence_score": 0.4,
            },
        }
        return presets.get(baseline_role, presets["warm_companion"])

    # --- Users & Persona ---
    @staticmethod
    def _serialize_user(row: dict[str, Any]) -> dict[str, Any]:
        return {
            "id": row["id"],
            "display_name": row["display_name"],
            "locale": row["locale"],
            "baseline_role": row["baseline_role"],
            "radar_opt_in": bool(row["radar_opt_in"]),
            "incognito_default": bool(row["incognito_default"]),
            "location_consent": bool(row["location_consent"]),
            "email": row.get("email"),
            "google_linked": bool(row.get("google_sub")),
            "avatar_url": row.get("avatar_url"),
            "notification_email": row.get("notification_email") or row.get("email"),
            "email_notifications": bool(row.get("email_notifications")),
            "age_verified_18": bool(row.get("age_verified_18")),
            "radar_night_hide": bool(
                1 if row.get("radar_night_hide") is None else row.get("radar_night_hide")
            ),
            "timezone_offset_minutes": int(
                120
                if row.get("timezone_offset_minutes") is None
                else row.get("timezone_offset_minutes")
            ),
            "user_gender": row.get("user_gender") or "unspecified",
            "age": row.get("age"),
            "voice_gender": row.get("voice_gender") or "female",
            "guardian_consent": bool(row.get("guardian_consent")),
            "terms_accepted_at": row.get("terms_accepted_at"),
            "created_at": row["created_at"],
        }

    def create_user(
        self,
        display_name: str,
        locale: str,
        baseline_role: str,
        radar_opt_in: bool,
        incognito_default: bool,
        location_consent: bool,
        *,
        email: str | None = None,
        google_sub: str | None = None,
        avatar_url: str | None = None,
        notification_email: str | None = None,
        email_notifications: bool = False,
        age_verified_18: bool = False,
        radar_night_hide: bool = True,
        timezone_offset_minutes: int = 120,
        user_gender: str = "unspecified",
        age: int | None = None,
        voice_gender: str = "female",
        guardian_consent: bool = False,
        terms_accepted_at: str | None = None,
        terms_accepted: bool = True,
    ) -> dict[str, Any]:
        user_id = str(uuid.uuid4())
        now = utc_now_iso()
        traits = self._default_traits(baseline_role, locale)
        is_minor = age is not None and age < 18
        effective_age_18 = bool(age_verified_18) if not is_minor else False
        effective_radar = False if is_minor else bool(radar_opt_in)
        effective_location = False if is_minor else bool(location_consent)
        norm_gender = user_gender if user_gender in {"male", "female", "unspecified"} else "unspecified"
        norm_voice = voice_gender if voice_gender in {"male", "female"} else "female"
        accepted_ts = terms_accepted_at or (now if terms_accepted else None)
        norm_email = email.strip().lower() if email and email.strip() else None
        norm_notif = (
            notification_email.strip().lower()
            if notification_email and notification_email.strip()
            else norm_email
        )
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO users (
                    id, display_name, locale, baseline_role,
                    radar_opt_in, incognito_default, location_consent,
                    email, google_sub, avatar_url, notification_email, email_notifications,
                    age_verified_18, radar_night_hide, timezone_offset_minutes,
                    user_gender, age, voice_gender, guardian_consent, terms_accepted_at,
                    created_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    user_id,
                    display_name,
                    locale,
                    baseline_role,
                    int(effective_radar),
                    int(incognito_default),
                    int(effective_location),
                    norm_email,
                    google_sub,
                    avatar_url,
                    norm_notif,
                    int(email_notifications),
                    int(effective_age_18),
                    int(radar_night_hide),
                    int(timezone_offset_minutes),
                    norm_gender,
                    age,
                    norm_voice,
                    int(guardian_consent),
                    accepted_ts,
                    now,
                ),
            )
            conn.execute(
                """
                INSERT INTO persona_profiles (user_id, baseline_role, traits_json, interaction_count, updated_at)
                VALUES (?, ?, ?, 0, ?)
                """,
                (user_id, baseline_role, json.dumps(traits, ensure_ascii=False), now),
            )
            # Seed identity memory so the companion always knows the user's name
            seed_parts = [f"اسم المستخدم المفضل: {display_name}"]
            if norm_gender == "male":
                seed_parts.append("الجنس: ولد/شاب")
            elif norm_gender == "female":
                seed_parts.append("الجنس: بنت/شابة")
            if age is not None:
                seed_parts.append(f"العمر: {age} سنة")
            conn.execute(
                """
                INSERT INTO memories (id, user_id, category, content, importance, embedding_json, user_verified, created_at)
                VALUES (?, ?, 'identity', ?, 5, NULL, 1, ?)
                """,
                (str(uuid.uuid4()), user_id, " | ".join(seed_parts), now),
            )
        return self.get_user(user_id)  # type: ignore[return-value]

    def get_user(self, user_id: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
            if not row:
                return None
            return self._serialize_user(row)

    def get_user_by_google_sub(self, google_sub: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM users WHERE google_sub = ?", (google_sub,)
            ).fetchone()
            return self._serialize_user(row) if row else None

    def get_user_by_email(self, email: str) -> dict[str, Any] | None:
        norm = email.strip().lower()
        if not norm:
            return None
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM users WHERE LOWER(email) = ?", (norm,)
            ).fetchone()
            return self._serialize_user(row) if row else None

    def upsert_google_user(
        self,
        *,
        google_sub: str,
        email: str,
        display_name: str,
        avatar_url: str | None = None,
        locale: str = "ar_eg",
        baseline_role: str = "warm_companion",
        link_user_id: str | None = None,
        user_gender: str = "unspecified",
        age: int | None = None,
        voice_gender: str = "female",
        terms_accepted: bool = False,
    ) -> dict[str, Any]:
        """Sign in with an existing Google-linked account, link a guest account, or create a new one."""
        norm_email = email.strip().lower()
        existing = self.get_user_by_google_sub(google_sub) or self.get_user_by_email(
            norm_email
        )
        if existing:
            notif_email = existing["notification_email"] or norm_email
            # Preserve an existing account's profile preferences when signing in from another device
            existing_gender = existing.get("user_gender") or "unspecified"
            next_gender = (
                existing_gender
                if existing_gender in {"male", "female"}
                else (user_gender if user_gender in {"male", "female"} else "unspecified")
            )
            next_age = existing.get("age") if existing.get("age") is not None else age
            next_age_18 = (
                False
                if (next_age is not None and next_age < 18)
                else bool(existing.get("age_verified_18"))
            )
            next_radar = bool(existing.get("radar_opt_in")) and next_age_18
            next_voice = existing.get("voice_gender") or (
                voice_gender if voice_gender in {"male", "female"} else "female"
            )
            next_terms_at = existing.get("terms_accepted_at") or (
                utc_now_iso() if terms_accepted else None
            )
            with self._conn() as conn:
                conn.execute(
                    """
                    UPDATE users
                    SET google_sub = ?, email = ?, avatar_url = ?, notification_email = ?,
                        user_gender = ?, age = ?, age_verified_18 = ?, radar_opt_in = ?, voice_gender = ?,
                        terms_accepted_at = ?
                    WHERE id = ?
                    """,
                    (
                        google_sub,
                        norm_email,
                        avatar_url or existing.get("avatar_url"),
                        notif_email,
                        next_gender,
                        next_age,
                        int(next_age_18),
                        int(next_radar),
                        next_voice,
                        next_terms_at,
                        existing["id"],
                    ),
                )
            return self.get_user(existing["id"])  # type: ignore[return-value]

        if link_user_id:
            with self._conn() as conn:
                raw_row = conn.execute(
                    "SELECT * FROM users WHERE id = ?", (link_user_id,)
                ).fetchone()
                if raw_row and (
                    not raw_row.get("google_sub")
                    or raw_row.get("google_sub") == google_sub
                ):
                    notif_email = raw_row.get("notification_email") or norm_email
                    enable_email = (
                        1 if not raw_row.get("email") else int(bool(raw_row.get("email_notifications")))
                    )
                    conn.execute(
                        """
                        UPDATE users
                        SET google_sub = ?, email = ?, avatar_url = ?, notification_email = ?, email_notifications = ?
                        WHERE id = ?
                        """,
                        (
                            google_sub,
                            norm_email,
                            avatar_url,
                            notif_email,
                            enable_email,
                            link_user_id,
                        ),
                    )
                    linked = self.get_user(link_user_id)
                    if linked:
                        return linked

        clean_name = display_name.strip() or norm_email.split("@")[0]
        return self.create_user(
            display_name=clean_name[:100],
            locale=locale,
            baseline_role=baseline_role,
            radar_opt_in=False,
            incognito_default=False,
            location_consent=False,
            email=norm_email,
            google_sub=google_sub,
            avatar_url=avatar_url,
            notification_email=norm_email,
            email_notifications=True,
            age_verified_18=False,
            user_gender=user_gender,
            age=age,
            voice_gender=voice_gender,
            terms_accepted=terms_accepted,
        )

    def update_email_settings(
        self,
        user_id: str,
        *,
        notification_email: str | None = None,
        email_notifications: bool | None = None,
    ) -> dict[str, Any] | None:
        user = self.get_user(user_id)
        if not user:
            return None
        new_email = (
            user["notification_email"]
            if notification_email is None
            else (notification_email.strip().lower() or None)
        )
        new_enabled = (
            user["email_notifications"]
            if email_notifications is None
            else email_notifications
        )
        with self._conn() as conn:
            conn.execute(
                """
                UPDATE users
                SET notification_email = ?, email_notifications = ?
                WHERE id = ?
                """,
                (new_email, int(new_enabled), user_id),
            )
        return self.get_user(user_id)

    def list_users(self) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute("SELECT id FROM users ORDER BY created_at DESC").fetchall()
        return [u for r in rows if (u := self.get_user(r["id"])) is not None]

    def update_user_consents(
        self,
        user_id: str,
        radar_opt_in: bool | None = None,
        incognito_default: bool | None = None,
        location_consent: bool | None = None,
        age_verified_18: bool | None = None,
        radar_night_hide: bool | None = None,
        timezone_offset_minutes: int | None = None,
        user_gender: str | None = None,
        age: int | None = None,
        voice_gender: str | None = None,
        guardian_consent: bool | None = None,
        terms_accepted: bool | None = None,
    ) -> dict[str, Any] | None:
        user = self.get_user(user_id)
        if not user:
            return None
        new_age_val = user.get("age") if age is None else age
        new_age = user["age_verified_18"] if age_verified_18 is None else bool(age_verified_18)
        new_radar = user["radar_opt_in"] if radar_opt_in is None else bool(radar_opt_in)
        new_incog = user["incognito_default"] if incognito_default is None else bool(incognito_default)
        new_loc = user["location_consent"] if location_consent is None else bool(location_consent)
        if new_age_val is not None and new_age_val < 18:
            new_age = False
            new_radar = False
            new_loc = False
        if age_verified_18 is False:
            new_radar = False
        new_night = user["radar_night_hide"] if radar_night_hide is None else bool(radar_night_hide)
        new_tz = (
            user["timezone_offset_minutes"]
            if timezone_offset_minutes is None
            else timezone_offset_minutes
        )
        new_gender = (
            user.get("user_gender") or "unspecified"
            if user_gender is None
            else user_gender
        )
        new_voice = (
            user.get("voice_gender") or "female"
            if voice_gender is None
            else voice_gender
        )
        new_guardian = (
            user.get("guardian_consent", False)
            if guardian_consent is None
            else bool(guardian_consent)
        )
        new_terms_at = (
            user.get("terms_accepted_at") or utc_now_iso()
            if terms_accepted is True
            else user.get("terms_accepted_at")
        )
        with self._conn() as conn:
            conn.execute(
                """
                UPDATE users
                SET radar_opt_in = ?, incognito_default = ?, location_consent = ?,
                    age_verified_18 = ?, radar_night_hide = ?, timezone_offset_minutes = ?,
                    user_gender = ?, age = ?, voice_gender = ?, guardian_consent = ?,
                    terms_accepted_at = ?
                WHERE id = ?
                """,
                (
                    int(new_radar),
                    int(new_incog),
                    int(new_loc),
                    int(new_age),
                    int(new_night),
                    int(new_tz),
                    new_gender,
                    new_age_val,
                    new_voice,
                    int(new_guardian),
                    new_terms_at,
                    user_id,
                ),
            )
            if not new_radar:
                conn.execute(
                    "UPDATE radar_locations SET is_visible = 0 WHERE user_id = ?",
                    (user_id,),
                )
        return self.get_user(user_id)

    def get_persona(self, user_id: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM persona_profiles WHERE user_id = ?", (user_id,)
            ).fetchone()
            if not row:
                return None
            return {
                "user_id": row["user_id"],
                "baseline_role": row["baseline_role"],
                "traits": json.loads(row["traits_json"]),
                "interaction_count": row["interaction_count"],
                "updated_at": row["updated_at"],
            }

    def update_persona(
        self,
        user_id: str,
        traits: dict[str, Any],
        increment_interactions: bool = True,
    ) -> dict[str, Any] | None:
        existing = self.get_persona(user_id)
        if not existing:
            return None
        count = existing["interaction_count"] + (1 if increment_interactions else 0)
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                UPDATE persona_profiles
                SET traits_json = ?, interaction_count = ?, updated_at = ?
                WHERE user_id = ?
                """,
                (json.dumps(traits, ensure_ascii=False), count, now, user_id),
            )
        return self.get_persona(user_id)

    def reset_persona(self, user_id: str) -> dict[str, Any] | None:
        user = self.get_user(user_id)
        if not user:
            return None
        traits = self._default_traits(user["baseline_role"], user["locale"])
        return self.update_persona(user_id, traits, increment_interactions=False)

    def set_baseline_role(
        self, user_id: str, baseline_role: str
    ) -> dict[str, Any] | None:
        user = self.get_user(user_id)
        if not user:
            return None
        traits = self._default_traits(baseline_role, user["locale"])
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                "UPDATE users SET baseline_role = ? WHERE id = ?",
                (baseline_role, user_id),
            )
            conn.execute(
                """
                UPDATE persona_profiles
                SET baseline_role = ?, traits_json = ?, updated_at = ?
                WHERE user_id = ?
                """,
                (
                    baseline_role,
                    json.dumps(traits, ensure_ascii=False),
                    now,
                    user_id,
                ),
            )
        return self.get_persona(user_id)

    # --- Memories (Memory Vault + Semantic Search) ---
    def add_memory(
        self,
        user_id: str,
        category: str,
        content: str,
        importance: int = 3,
        embedding: list[float] | None = None,
        user_verified: bool = False,
    ) -> dict[str, Any]:
        mem_id = str(uuid.uuid4())
        now = utc_now_iso()
        emb_json = json.dumps(embedding) if embedding else None
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO memories (id, user_id, category, content, importance, embedding_json, user_verified, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    mem_id,
                    user_id,
                    category,
                    content.strip(),
                    max(1, min(5, int(importance))),
                    emb_json,
                    int(user_verified),
                    now,
                ),
            )
        return self.get_memory(mem_id)  # type: ignore[return-value]

    def get_memory(self, memory_id: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute("SELECT * FROM memories WHERE id = ?", (memory_id,)).fetchone()
            if not row:
                return None
            return {
                "id": row["id"],
                "user_id": row["user_id"],
                "category": row["category"],
                "content": row["content"],
                "importance": row["importance"],
                "has_embedding": row["embedding_json"] is not None,
                "user_verified": bool(row["user_verified"]),
                "created_at": row["created_at"],
            }

    def list_memories(self, user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                """
                SELECT id, user_id, category, content, importance, embedding_json, user_verified, created_at
                FROM memories WHERE user_id = ?
                ORDER BY importance DESC, created_at DESC
                """,
                (user_id,),
            ).fetchall()
        return [
            {
                "id": r["id"],
                "user_id": r["user_id"],
                "category": r["category"],
                "content": r["content"],
                "importance": r["importance"],
                "has_embedding": r["embedding_json"] is not None,
                "user_verified": bool(r["user_verified"]),
                "created_at": r["created_at"],
            }
            for r in rows
        ]

    def search_memories(
        self,
        user_id: str,
        query_text: str,
        query_embedding: list[float] | None = None,
        limit: int = 8,
    ) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT * FROM memories WHERE user_id = ?", (user_id,)
            ).fetchall()

        query_terms = {t.lower() for t in query_text.split() if len(t) > 1}
        scored: list[tuple[float, dict[str, Any]]] = []
        for r in rows:
            emb = json.loads(r["embedding_json"]) if r["embedding_json"] else None
            semantic = (
                cosine_similarity(query_embedding, emb)
                if query_embedding and emb
                else 0.0
            )
            content_lower = r["content"].lower()
            keyword_hits = sum(1 for term in query_terms if term in content_lower)
            keyword_score = min(1.0, keyword_hits * 0.25)
            importance_boost = r["importance"] * 0.08
            identity_boost = 0.25 if r["category"] == "identity" else 0.0
            score = semantic + keyword_score + importance_boost + identity_boost
            scored.append(
                (
                    score,
                    {
                        "id": r["id"],
                        "category": r["category"],
                        "content": r["content"],
                        "importance": r["importance"],
                        "score": round(score, 4),
                    },
                )
            )
        scored.sort(key=lambda item: item[0], reverse=True)
        return [item[1] for item in scored[:limit]]

    def update_memory(
        self,
        memory_id: str,
        category: str | None = None,
        content: str | None = None,
        importance: int | None = None,
        embedding: list[float] | None = None,
        user_verified: bool | None = None,
    ) -> dict[str, Any] | None:
        existing = self.get_memory(memory_id)
        if not existing:
            return None
        new_cat = category or existing["category"]
        new_content = content.strip() if content else existing["content"]
        new_imp = importance if importance is not None else existing["importance"]
        new_ver = user_verified if user_verified is not None else existing["user_verified"]
        with self._conn() as conn:
            if embedding is not None:
                conn.execute(
                    """
                    UPDATE memories
                    SET category = ?, content = ?, importance = ?, embedding_json = ?, user_verified = ?
                    WHERE id = ?
                    """,
                    (
                        new_cat,
                        new_content,
                        new_imp,
                        json.dumps(embedding),
                        int(new_ver),
                        memory_id,
                    ),
                )
            else:
                conn.execute(
                    """
                    UPDATE memories
                    SET category = ?, content = ?, importance = ?, user_verified = ?
                    WHERE id = ?
                    """,
                    (new_cat, new_content, new_imp, int(new_ver), memory_id),
                )
        return self.get_memory(memory_id)

    def delete_memory(self, memory_id: str) -> bool:
        with self._conn() as conn:
            cur = conn.execute("DELETE FROM memories WHERE id = ?", (memory_id,))
            return cur.rowcount > 0

    def clear_memories(self, user_id: str) -> int:
        with self._conn() as conn:
            cur = conn.execute("DELETE FROM memories WHERE user_id = ?", (user_id,))
            return cur.rowcount

    # --- Messages ---
    def add_message(
        self,
        user_id: str,
        role: str,
        content: str,
        media_type: str | None = None,
        is_incognito: bool = False,
    ) -> dict[str, Any]:
        msg_id = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO messages (id, user_id, role, content, media_type, is_incognito, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (msg_id, user_id, role, content, media_type, int(is_incognito), now),
            )
        return {
            "id": msg_id,
            "user_id": user_id,
            "role": role,
            "content": content,
            "media_type": media_type,
            "is_incognito": is_incognito,
            "created_at": now,
        }

    def list_recent_messages(
        self, user_id: str, limit: int = 12, include_incognito: bool = False
    ) -> list[dict[str, Any]]:
        query = """
            SELECT * FROM messages
            WHERE user_id = ?
        """
        if not include_incognito:
            query += " AND is_incognito = 0"
        query += " ORDER BY created_at DESC LIMIT ?"
        with self._conn() as conn:
            rows = conn.execute(query, (user_id, limit)).fetchall()
        items = [
            {
                "id": r["id"],
                "role": r["role"],
                "content": r["content"],
                "media_type": r["media_type"],
                "is_incognito": bool(r["is_incognito"]),
                "created_at": r["created_at"],
            }
            for r in rows
        ]
        items.reverse()
        return items

    def list_messages_for_context(
        self,
        user_id: str,
        *,
        recent_limit: int = 10,
        total_limit: int = 30,
        include_incognito: bool = False,
    ) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        """Return (older_messages, recent_messages) chronologically for structured context."""
        all_msgs = self.list_recent_messages(
            user_id, limit=max(recent_limit, total_limit), include_incognito=include_incognito
        )
        if len(all_msgs) <= recent_limit:
            return [], all_msgs
        split_at = len(all_msgs) - recent_limit
        return all_msgs[:split_at], all_msgs[split_at:]

    def clear_messages(self, user_id: str) -> int:
        with self._conn() as conn:
            cur = conn.execute("DELETE FROM messages WHERE user_id = ?", (user_id,))
            return cur.rowcount

    # --- Reminders (Done / Pass / Snooze) ---
    def find_duplicate_pending_reminder(
        self,
        user_id: str,
        title: str,
        due_at: str,
        *,
        created_within_seconds: int = 180,
    ) -> dict[str, Any] | None:
        """Return an already-created pending reminder matching title and due time closely."""
        norm_title = " ".join((title or "").strip().lower().split())
        if not norm_title:
            return None
        try:
            target_due = datetime.fromisoformat(due_at.replace("Z", "+00:00"))
        except Exception:
            target_due = None
        now_utc = datetime.now(timezone.utc)
        for rem in self.list_reminders(user_id, status="pending"):
            rem_title = " ".join((rem.get("title") or "").strip().lower().split())
            if rem_title != norm_title:
                continue
            try:
                created_dt = datetime.fromisoformat(
                    str(rem.get("created_at") or "").replace("Z", "+00:00")
                )
                if created_dt.tzinfo is None:
                    created_dt = created_dt.replace(tzinfo=timezone.utc)
                if (now_utc - created_dt).total_seconds() > created_within_seconds:
                    continue
            except Exception:
                continue
            if rem.get("due_at") == due_at:
                return rem
            if target_due is not None:
                try:
                    rem_due = datetime.fromisoformat(
                        str(rem.get("due_at") or "").replace("Z", "+00:00")
                    )
                    if target_due.tzinfo is None:
                        target_due = target_due.replace(tzinfo=timezone.utc)
                    if rem_due.tzinfo is None:
                        rem_due = rem_due.replace(tzinfo=timezone.utc)
                    if abs((target_due - rem_due).total_seconds()) <= 120:
                        return rem
                except Exception:
                    pass
        return None
    def create_reminder(
        self, user_id: str, title: str, due_at: str, notes: str | None = None
    ) -> dict[str, Any]:
        rem_id = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO reminders (id, user_id, title, notes, due_at, status, snooze_count, pass_count, followup_sent, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, 'pending', 0, 0, 0, ?, ?)
                """,
                (rem_id, user_id, title.strip(), notes, due_at, now, now),
            )
        return self.get_reminder(rem_id)  # type: ignore[return-value]

    def get_reminder(self, reminder_id: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            r = conn.execute("SELECT * FROM reminders WHERE id = ?", (reminder_id,)).fetchone()
            if not r:
                return None
            return {
                "id": r["id"],
                "user_id": r["user_id"],
                "title": r["title"],
                "notes": r["notes"],
                "due_at": r["due_at"],
                "status": r["status"],
                "snooze_count": r["snooze_count"],
                "pass_count": r["pass_count"],
                "followup_sent": bool(r["followup_sent"]),
                "email_sent_at": r.get("email_sent_at"),
                "push_sent_at": r.get("push_sent_at"),
                "source_tag": r.get("source_tag"),
                "created_at": r["created_at"],
                "updated_at": r["updated_at"],
            }

    def list_reminders(
        self, user_id: str, status: str | None = None
    ) -> list[dict[str, Any]]:
        with self._conn() as conn:
            if status:
                rows = conn.execute(
                    "SELECT id FROM reminders WHERE user_id = ? AND status = ? ORDER BY due_at ASC",
                    (user_id, status),
                ).fetchall()
            else:
                rows = conn.execute(
                    "SELECT id FROM reminders WHERE user_id = ? ORDER BY due_at ASC",
                    (user_id,),
                ).fetchall()
        return [rem for r in rows if (rem := self.get_reminder(r["id"])) is not None]

    def update_reminder(
        self,
        reminder_id: str,
        *,
        title: str | None = None,
        due_at: str | None = None,
        notes: str | None = None,
    ) -> dict[str, Any] | None:
        existing = self.get_reminder(reminder_id)
        if not existing:
            return None
        next_title = title.strip() if title and title.strip() else existing["title"]
        next_due = due_at if due_at is not None else existing["due_at"]
        next_notes = notes if notes is not None else existing.get("notes")
        now = utc_now_iso()
        with self._conn() as conn:
            if due_at is not None and due_at != existing["due_at"]:
                conn.execute(
                    """
                    UPDATE reminders
                    SET title = ?, due_at = ?, notes = ?, status = 'pending', push_sent_at = NULL, email_sent_at = NULL, updated_at = ?
                    WHERE id = ?
                    """,
                    (next_title, next_due, next_notes, now, reminder_id),
                )
            else:
                conn.execute(
                    """
                    UPDATE reminders
                    SET title = ?, notes = ?, updated_at = ?
                    WHERE id = ?
                    """,
                    (next_title, next_notes, now, reminder_id),
                )
        return self.get_reminder(reminder_id)

    def delete_reminder(self, reminder_id: str) -> bool:
        with self._conn() as conn:
            cur = conn.execute("DELETE FROM reminders WHERE id = ?", (reminder_id,))
            return cur.rowcount > 0

    def apply_reminder_action(
        self, reminder_id: str, action: str, new_due_at: str | None = None
    ) -> dict[str, Any] | None:
        existing = self.get_reminder(reminder_id)
        if not existing:
            return None
        now = utc_now_iso()
        status = existing["status"]
        snooze_count = existing["snooze_count"]
        pass_count = existing["pass_count"]
        due_at = existing["due_at"]

        if action == "done":
            status = "done"
        elif action == "pass":
            status = "passed"
            pass_count += 1
        elif action == "snooze":
            status = "snoozed"
            snooze_count += 1
            if new_due_at:
                due_at = new_due_at

        with self._conn() as conn:
            if action == "snooze":
                conn.execute(
                    """
                    UPDATE reminders
                    SET status = ?, snooze_count = ?, pass_count = ?, due_at = ?, push_sent_at = NULL, updated_at = ?
                    WHERE id = ?
                    """,
                    (status, snooze_count, pass_count, due_at, now, reminder_id),
                )
            else:
                conn.execute(
                    """
                    UPDATE reminders
                    SET status = ?, snooze_count = ?, pass_count = ?, due_at = ?, updated_at = ?
                    WHERE id = ?
                    """,
                    (status, snooze_count, pass_count, due_at, now, reminder_id),
                )
        return self.get_reminder(reminder_id)

    def mark_reminder_followup_sent(self, reminder_id: str) -> None:
        with self._conn() as conn:
            conn.execute(
                "UPDATE reminders SET followup_sent = 1, updated_at = ? WHERE id = ?",
                (utc_now_iso(), reminder_id),
            )

    def mark_reminder_email_sent(self, reminder_id: str) -> dict[str, Any] | None:
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                "UPDATE reminders SET email_sent_at = ?, updated_at = ? WHERE id = ?",
                (now, now, reminder_id),
            )
        return self.get_reminder(reminder_id)

    def mark_reminder_push_sent(self, reminder_id: str) -> dict[str, Any] | None:
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                "UPDATE reminders SET push_sent_at = ?, updated_at = ? WHERE id = ?",
                (now, now, reminder_id),
            )
        return self.get_reminder(reminder_id)

    def list_due_reminders(
        self, now_utc: datetime | None = None, user_id: str | None = None
    ) -> list[dict[str, Any]]:
        """Return active reminders whose due_at timestamp is <= now and have not been pushed yet."""
        now = now_utc or datetime.now(timezone.utc)
        with self._conn() as conn:
            if user_id:
                rows = conn.execute(
                    """
                    SELECT * FROM reminders
                    WHERE user_id = ? AND status IN ('pending', 'snoozed') AND push_sent_at IS NULL
                    ORDER BY due_at ASC
                    """,
                    (user_id,),
                ).fetchall()
            else:
                rows = conn.execute(
                    """
                    SELECT * FROM reminders
                    WHERE status IN ('pending', 'snoozed') AND push_sent_at IS NULL
                    ORDER BY due_at ASC
                    """
                ).fetchall()
        due: list[dict[str, Any]] = []
        tz_cache: dict[str, int] = {}
        for r in rows:
            try:
                parsed = datetime.fromisoformat(str(r["due_at"]).replace("Z", "+00:00"))
                if parsed.tzinfo is None:
                    uid = str(r["user_id"])
                    if uid not in tz_cache:
                        u = self.get_user(uid)
                        tz_cache[uid] = int(u.get("timezone_offset_minutes", 120)) if u else 120
                    parsed = parsed.replace(tzinfo=timezone(timedelta(minutes=tz_cache[uid])))
                if parsed <= now:
                    if (rem := self.get_reminder(r["id"])) is not None:
                        due.append(rem)
            except Exception:
                continue
        return due

    # --- Emergency Contacts & SOS ---
    def add_emergency_contact(
        self,
        user_id: str,
        contact_name: str,
        phone_number: str,
        relation: str | None,
        priority: int,
    ) -> dict[str, Any]:
        cid = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO emergency_contacts (id, user_id, contact_name, phone_number, relation, priority, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (cid, user_id, contact_name.strip(), phone_number.strip(), relation, priority, now),
            )
        return {
            "id": cid,
            "user_id": user_id,
            "contact_name": contact_name.strip(),
            "phone_number": phone_number.strip(),
            "relation": relation,
            "priority": priority,
            "created_at": now,
        }

    def list_emergency_contacts(self, user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT * FROM emergency_contacts WHERE user_id = ? ORDER BY priority ASC, created_at ASC",
                (user_id,),
            ).fetchall()
        return [dict(r) for r in rows]

    def get_emergency_contact(self, contact_id: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM emergency_contacts WHERE id = ?", (contact_id,)
            ).fetchone()
        return dict(row) if row else None

    def get_friendship(self, friendship_id: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM friendships WHERE id = ?", (friendship_id,)
            ).fetchone()
        return dict(row) if row else None

    def delete_emergency_contact(self, contact_id: str) -> bool:
        with self._conn() as conn:
            cur = conn.execute("DELETE FROM emergency_contacts WHERE id = ?", (contact_id,))
            return cur.rowcount > 0

    def log_sos_event(
        self,
        user_id: str,
        latitude: float,
        longitude: float,
        message: str,
        notified_contacts: list[dict[str, Any]],
    ) -> dict[str, Any]:
        eid = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO sos_events (id, user_id, latitude, longitude, message, notified_contacts_json, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    eid,
                    user_id,
                    latitude,
                    longitude,
                    message,
                    json.dumps(notified_contacts, ensure_ascii=False),
                    now,
                ),
            )
        return {
            "id": eid,
            "user_id": user_id,
            "latitude": latitude,
            "longitude": longitude,
            "message": message,
            "notified_contacts": notified_contacts,
            "created_at": now,
        }

    # --- Friend Radar & Social Goals ---
    def upsert_radar_location(
        self,
        user_id: str,
        latitude: float,
        longitude: float,
        current_goal: str | None,
        is_visible: bool,
    ) -> dict[str, Any]:
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO radar_locations (user_id, latitude, longitude, current_goal, is_visible, updated_at)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(user_id) DO UPDATE SET
                    latitude = excluded.latitude,
                    longitude = excluded.longitude,
                    current_goal = excluded.current_goal,
                    is_visible = excluded.is_visible,
                    updated_at = excluded.updated_at
                """,
                (user_id, latitude, longitude, current_goal, int(is_visible), now),
            )
        return {
            "user_id": user_id,
            "current_goal": current_goal,
            "is_visible": is_visible,
            "updated_at": now,
        }

    def list_visible_radar_users(self, exclude_user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                """
                SELECT r.user_id, r.latitude, r.longitude, r.current_goal, r.updated_at,
                       u.display_name, u.radar_opt_in, u.age_verified_18,
                       u.radar_night_hide, u.timezone_offset_minutes
                FROM radar_locations r
                JOIN users u ON u.id = r.user_id
                WHERE r.is_visible = 1
                  AND u.radar_opt_in = 1
                  AND u.age_verified_18 = 1
                  AND r.user_id != ?
                  AND NOT EXISTS (
                      SELECT 1 FROM user_blocks b
                      WHERE (b.blocker_id = ? AND b.blocked_id = r.user_id)
                         OR (b.blocker_id = r.user_id AND b.blocked_id = ?)
                  )
                """,
                (exclude_user_id, exclude_user_id, exclude_user_id),
            ).fetchall()
        return [dict(r) for r in rows]

    # --- Radar Safety (Block & Report) ---
    def is_blocked_pair(self, user_a: str, user_b: str) -> bool:
        with self._conn() as conn:
            row = conn.execute(
                """
                SELECT id FROM user_blocks
                WHERE (blocker_id = ? AND blocked_id = ?)
                   OR (blocker_id = ? AND blocked_id = ?)
                """,
                (user_a, user_b, user_b, user_a),
            ).fetchone()
        return row is not None

    def block_user(self, blocker_id: str, blocked_id: str) -> dict[str, Any]:
        now = utc_now_iso()
        bid = str(uuid.uuid4())
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO user_blocks (id, blocker_id, blocked_id, created_at)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(blocker_id, blocked_id) DO NOTHING
                """,
                (bid, blocker_id, blocked_id, now),
            )
            conn.execute(
                """
                DELETE FROM friendships
                WHERE (requester_id = ? AND addressee_id = ?)
                   OR (requester_id = ? AND addressee_id = ?)
                """,
                (blocker_id, blocked_id, blocked_id, blocker_id),
            )
        return {"blocker_id": blocker_id, "blocked_id": blocked_id, "created_at": now}

    def unblock_user(self, blocker_id: str, blocked_id: str) -> bool:
        with self._conn() as conn:
            cur = conn.execute(
                "DELETE FROM user_blocks WHERE blocker_id = ? AND blocked_id = ?",
                (blocker_id, blocked_id),
            )
            return cur.rowcount > 0

    def list_blocked_users(self, user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                """
                SELECT b.id, b.blocked_id, b.created_at, u.display_name
                FROM user_blocks b
                JOIN users u ON u.id = b.blocked_id
                WHERE b.blocker_id = ?
                ORDER BY b.created_at DESC
                """,
                (user_id,),
            ).fetchall()
        return [dict(r) for r in rows]

    def report_user(
        self,
        *,
        reporter_id: str,
        reported_id: str,
        reason: str,
        details: str | None = None,
        also_block: bool = True,
    ) -> dict[str, Any]:
        rid = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO user_reports (id, reporter_id, reported_id, reason, details, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (rid, reporter_id, reported_id, reason.strip(), details, now),
            )
        if also_block:
            self.block_user(reporter_id, reported_id)
        return {
            "id": rid,
            "reporter_id": reporter_id,
            "reported_id": reported_id,
            "reason": reason.strip(),
            "blocked": also_block,
            "created_at": now,
        }

    def get_radar_location(self, user_id: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM radar_locations WHERE user_id = ?", (user_id,)
            ).fetchone()
        return dict(row) if row else None

    def create_friend_request(self, requester_id: str, addressee_id: str) -> dict[str, Any]:
        now = utc_now_iso()
        with self._conn() as conn:
            existing = conn.execute(
                """
                SELECT * FROM friendships
                WHERE (requester_id = ? AND addressee_id = ?)
                   OR (requester_id = ? AND addressee_id = ?)
                """,
                (requester_id, addressee_id, addressee_id, requester_id),
            ).fetchone()
            if existing:
                return self._row_to_friendship(existing)
            fid = str(uuid.uuid4())
            conn.execute(
                """
                INSERT INTO friendships (id, requester_id, addressee_id, status, share_exact_location, location_expires_at, created_at)
                VALUES (?, ?, ?, 'pending', 0, NULL, ?)
                """,
                (fid, requester_id, addressee_id, now),
            )
            row = conn.execute("SELECT * FROM friendships WHERE id = ?", (fid,)).fetchone()
            return self._row_to_friendship(row)

    def respond_friend_request(
        self, friendship_id: str, acting_user_id: str, decision: str
    ) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM friendships WHERE id = ?", (friendship_id,)
            ).fetchone()
            if not row:
                return None
            if row["addressee_id"] != acting_user_id:
                raise PermissionError("Only the addressee can respond to a friend request.")
            conn.execute(
                "UPDATE friendships SET status = ? WHERE id = ?", (decision, friendship_id)
            )
            updated = conn.execute(
                "SELECT * FROM friendships WHERE id = ?", (friendship_id,)
            ).fetchone()
            return self._row_to_friendship(updated)

    def update_friend_location_sharing(
        self,
        friendship_id: str,
        acting_user_id: str,
        share_exact: bool,
        expires_at: str | None,
    ) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM friendships WHERE id = ?", (friendship_id,)
            ).fetchone()
            if not row:
                return None
            if acting_user_id not in (row["requester_id"], row["addressee_id"]):
                raise PermissionError("User is not part of this friendship.")
            if row["status"] != "accepted":
                raise ValueError("Friendship must be accepted before sharing exact location.")
            conn.execute(
                """
                UPDATE friendships
                SET share_exact_location = ?, location_expires_at = ?
                WHERE id = ?
                """,
                (int(share_exact), expires_at if share_exact else None, friendship_id),
            )
            updated = conn.execute(
                "SELECT * FROM friendships WHERE id = ?", (friendship_id,)
            ).fetchone()
            return self._row_to_friendship(updated)

    def list_friendships(self, user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                """
                SELECT f.*, u1.display_name AS requester_name, u2.display_name AS addressee_name
                FROM friendships f
                JOIN users u1 ON u1.id = f.requester_id
                JOIN users u2 ON u2.id = f.addressee_id
                WHERE f.requester_id = ? OR f.addressee_id = ?
                ORDER BY f.created_at DESC
                """,
                (user_id, user_id),
            ).fetchall()
        results = []
        for r in rows:
            item = self._row_to_friendship(r)
            item["requester_name"] = r["requester_name"]
            item["addressee_name"] = r["addressee_name"]
            results.append(item)
        return results

    @staticmethod
    def _row_to_friendship(row: Mapping[str, Any]) -> dict[str, Any]:
        return {
            "id": row["id"],
            "requester_id": row["requester_id"],
            "addressee_id": row["addressee_id"],
            "status": row["status"],
            "share_exact_location": bool(row["share_exact_location"]),
            "location_expires_at": row["location_expires_at"],
            "created_at": row["created_at"],
        }

    def add_shared_goal(self, user_id: str, title: str, category: str) -> dict[str, Any]:
        gid = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO shared_goals (id, user_id, title, category, completed, created_at)
                VALUES (?, ?, ?, ?, 0, ?)
                """,
                (gid, user_id, title.strip(), category.strip(), now),
            )
        return {
            "id": gid,
            "user_id": user_id,
            "title": title.strip(),
            "category": category.strip(),
            "completed": False,
            "created_at": now,
        }

    def list_shared_goals(self, user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT * FROM shared_goals WHERE user_id = ? ORDER BY created_at DESC",
                (user_id,),
            ).fetchall()
        return [
            {
                "id": r["id"],
                "user_id": r["user_id"],
                "title": r["title"],
                "category": r["category"],
                "completed": bool(r["completed"]),
                "created_at": r["created_at"],
            }
            for r in rows
        ]

    # --- App Settings & Web Push Subscriptions ---
    def get_setting(self, key: str) -> str | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT value FROM app_settings WHERE key = ?", (key,)
            ).fetchone()
        return str(row["value"]) if row else None

    def set_setting(self, key: str, value: str) -> None:
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO app_settings (key, value, updated_at)
                VALUES (?, ?, ?)
                ON CONFLICT(key) DO UPDATE SET
                    value = excluded.value,
                    updated_at = excluded.updated_at
                """,
                (key, value, now),
            )

    def save_push_subscription(
        self,
        *,
        user_id: str,
        endpoint: str,
        p256dh: str,
        auth: str,
        user_agent: str | None = None,
    ) -> dict[str, Any]:
        sid = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO push_subscriptions (id, user_id, endpoint, p256dh, auth, user_agent, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(user_id, endpoint) DO UPDATE SET
                    p256dh = excluded.p256dh,
                    auth = excluded.auth,
                    user_agent = excluded.user_agent
                """,
                (sid, user_id, endpoint.strip(), p256dh.strip(), auth.strip(), user_agent, now),
            )
        return {"user_id": user_id, "endpoint": endpoint.strip(), "created_at": now}

    def list_push_subscriptions(self, user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT * FROM push_subscriptions WHERE user_id = ? ORDER BY created_at DESC",
                (user_id,),
            ).fetchall()
        return [dict(r) for r in rows]

    def delete_push_subscription_by_endpoint(self, endpoint: str) -> int:
        with self._conn() as conn:
            cur = conn.execute(
                "DELETE FROM push_subscriptions WHERE endpoint = ?", (endpoint,)
            )
            return cur.rowcount

    # --- Mood Journal, Weekly Insights & Habits ---
    def add_mood_log(
        self, user_id: str, mood: str, energy: int = 3, note: str | None = None
    ) -> dict[str, Any]:
        mid = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO mood_logs (id, user_id, mood, energy, note, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (mid, user_id, mood, max(1, min(5, int(energy))), note, now),
            )
        return {
            "id": mid,
            "user_id": user_id,
            "mood": mood,
            "energy": max(1, min(5, int(energy))),
            "note": note,
            "created_at": now,
        }

    def list_mood_logs(self, user_id: str, limit: int = 30) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT * FROM mood_logs WHERE user_id = ? ORDER BY created_at DESC LIMIT ?",
                (user_id, limit),
            ).fetchall()
        return [dict(r) for r in rows]

    def create_habit(self, user_id: str, title: str, frequency: str = "daily") -> dict[str, Any]:
        hid = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO habits (id, user_id, title, frequency, current_streak, best_streak, last_checkin_date, created_at)
                VALUES (?, ?, ?, ?, 0, 0, NULL, ?)
                """,
                (hid, user_id, title.strip(), frequency, now),
            )
        return self.get_habit(hid)  # type: ignore[return-value]

    def get_habit(self, habit_id: str) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute("SELECT * FROM habits WHERE id = ?", (habit_id,)).fetchone()
        return dict(row) if row else None

    def list_habits(self, user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT * FROM habits WHERE user_id = ? ORDER BY created_at DESC",
                (user_id,),
            ).fetchall()
        return [dict(r) for r in rows]

    def checkin_habit(self, habit_id: str, local_date_str: str | None = None) -> dict[str, Any] | None:
        habit = self.get_habit(habit_id)
        if not habit:
            return None
        today_str = (
            local_date_str.strip()
            if local_date_str and local_date_str.strip()
            else datetime.now(timezone.utc).date().isoformat()
        )
        last = habit.get("last_checkin_date")
        streak = int(habit.get("current_streak") or 0)
        best = int(habit.get("best_streak") or 0)

        if last == today_str:
            return habit

        try:
            today_d = datetime.fromisoformat(today_str).date()
            yesterday_str = (today_d - timedelta(days=1)).isoformat()
            streak = (streak + 1) if last == yesterday_str else 1
        except ValueError:
            streak = streak + 1 if last else 1

        best = max(best, streak)
        with self._conn() as conn:
            conn.execute(
                """
                UPDATE habits
                SET current_streak = ?, best_streak = ?, last_checkin_date = ?
                WHERE id = ?
                """,
                (streak, best, today_str, habit_id),
            )
        return self.get_habit(habit_id)

    def delete_habit(self, habit_id: str) -> bool:
        with self._conn() as conn:
            cur = conn.execute("DELETE FROM habits WHERE id = ?", (habit_id,))
            return cur.rowcount > 0

    def get_weekly_insights(self, user_id: str) -> dict[str, Any]:
        """Compute non-diagnostic productivity, streak, and mood summary over the last 7 days."""
        cutoff = datetime.now(timezone.utc) - timedelta(days=7)
        reminders = self.list_reminders(user_id)
        moods = self.list_mood_logs(user_id, limit=60)
        habits = self.list_habits(user_id)

        done_last_7d = 0
        day_counts: dict[str, int] = {}
        day_names_ar = {
            "Monday": "الإثنين",
            "Tuesday": "الثلاثاء",
            "Wednesday": "الأربعاء",
            "Thursday": "الخميس",
            "Friday": "الجمعة",
            "Saturday": "السبت",
            "Sunday": "الأحد",
        }
        for r in reminders:
            if r["status"] == "done":
                try:
                    dt = datetime.fromisoformat(str(r["updated_at"]).replace("Z", "+00:00"))
                    if dt.tzinfo is None:
                        dt = dt.replace(tzinfo=timezone.utc)
                    if dt >= cutoff:
                        done_last_7d += 1
                        day_key = day_names_ar.get(dt.strftime("%A"), dt.strftime("%A"))
                        day_counts[day_key] = day_counts.get(day_key, 0) + 1
                except Exception:
                    continue

        top_day = max(day_counts.items(), key=lambda kv: kv[1])[0] if day_counts else None
        mood_counts: dict[str, int] = {}
        energy_sum = 0
        mood_7d = 0
        for m in moods:
            try:
                dt = datetime.fromisoformat(str(m["created_at"]).replace("Z", "+00:00"))
                if dt.tzinfo is None:
                    dt = dt.replace(tzinfo=timezone.utc)
                if dt >= cutoff:
                    mood_7d += 1
                    mood_counts[m["mood"]] = mood_counts.get(m["mood"], 0) + 1
                    energy_sum += int(m["energy"])
            except Exception:
                continue

        return {
            "completed_reminders_7d": done_last_7d,
            "pending_reminders_total": sum(
                1 for r in reminders if r["status"] in {"pending", "snoozed"}
            ),
            "most_productive_day": top_day,
            "mood_checkins_7d": mood_7d,
            "mood_breakdown": mood_counts,
            "average_energy_7d": round(energy_sum / mood_7d, 1) if mood_7d else None,
            "best_habit_streak": max(
                (int(h["best_streak"]) for h in habits), default=0
            ),
            "active_habits_count": len(habits),
        }

    # --- Analytics, GDPR Export & Account Deletion ---
    def log_api_event(
        self,
        *,
        event_type: str,
        model_name: str | None = None,
        used_fallback: bool = False,
        latency_ms: int = 0,
    ) -> None:
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO api_events (id, event_type, model_name, used_fallback, latency_ms, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    str(uuid.uuid4()),
                    event_type,
                    model_name,
                    int(used_fallback),
                    int(latency_ms),
                    utc_now_iso(),
                ),
            )

    def get_analytics_summary(self) -> dict[str, Any]:
        with self._conn() as conn:
            users_count = conn.execute("SELECT COUNT(*) AS c FROM users").fetchone()["c"]
            msgs_count = conn.execute("SELECT COUNT(*) AS c FROM messages").fetchone()["c"]
            rems_count = conn.execute("SELECT COUNT(*) AS c FROM reminders").fetchone()["c"]
            mems_count = conn.execute("SELECT COUNT(*) AS c FROM memories").fetchone()["c"]
            subs_count = conn.execute("SELECT COUNT(*) AS c FROM push_subscriptions").fetchone()["c"]
            events = conn.execute(
                "SELECT model_name, used_fallback, latency_ms FROM api_events"
            ).fetchall()

        model_counts: dict[str, int] = {}
        fallback_count = 0
        latencies: list[int] = []
        for ev in events:
            m = ev.get("model_name") or "unknown"
            model_counts[m] = model_counts.get(m, 0) + 1
            if ev.get("used_fallback"):
                fallback_count += 1
            if ev.get("latency_ms"):
                latencies.append(int(ev["latency_ms"]))
        total_ai = len(events)
        return {
            "total_users": int(users_count),
            "total_messages": int(msgs_count),
            "total_reminders": int(rems_count),
            "total_memories": int(mems_count),
            "push_subscriptions": int(subs_count),
            "ai_calls_recorded": total_ai,
            "fallback_rate_percent": round((fallback_count / total_ai) * 100, 1)
            if total_ai
            else 0.0,
            "average_ai_latency_ms": round(sum(latencies) / len(latencies))
            if latencies
            else 0,
            "models_usage": model_counts,
        }

    def add_contact_message(
        self,
        *,
        name: str,
        category: str,
        message: str,
        email: str | None = None,
        user_id: str | None = None,
    ) -> dict[str, Any]:
        cid = str(uuid.uuid4())
        now = utc_now_iso()
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO contact_messages (id, user_id, name, email, category, message, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (cid, user_id, name, email, category, message, now),
            )
        return {
            "id": cid,
            "user_id": user_id,
            "name": name,
            "email": email,
            "category": category,
            "message": message,
            "created_at": now,
        }

    def export_user_data(self, user_id: str) -> dict[str, Any] | None:
        user = self.get_user(user_id)
        if not user:
            return None
        return {
            "exported_at": utc_now_iso(),
            "user": user,
            "persona": self.get_persona(user_id),
            "memories": self.list_memories(user_id),
            "reminders": self.list_reminders(user_id),
            "messages": self.list_recent_messages(
                user_id, limit=200, include_incognito=True
            ),
            "mood_logs": self.list_mood_logs(user_id, limit=200),
            "habits": self.list_habits(user_id),
            "emergency_contacts": self.list_emergency_contacts(user_id),
            "friendships": self.list_friendships(user_id),
            "blocked_users": self.list_blocked_users(user_id),
            "shared_goals": self.list_shared_goals(user_id),
            "daily_plan_items": self.list_all_daily_plan_items(user_id),
        }

    # --- Daily Detailed Study/Task List & Azkar Tracker ---
    _DEFAULT_AZKAR: tuple[dict[str, Any], ...] = (
        {
            "key": "subhanallah_wabihamdihi",
            "title": "سبحان الله وبحمده",
            "subtitle": "«مَن قال سبحان الله وبحمده في يوم مائة مرة، حُطّت خطاياه وإن كانت مثل زبد البحر» متفق عليه",
            "target": 100,
        },
        {
            "key": "astaghfirullah",
            "title": "أستغفر الله العظيم وأتوب إليه",
            "subtitle": "استغفار يفتح أبواب الرزق والبركة ويُطمئن القلب",
            "target": 100,
        },
        {
            "key": "subhanallah",
            "title": "سبحان الله",
            "subtitle": "تُكتب لك بها حسنة وتُحط عنك بها سيئة",
            "target": 33,
        },
        {
            "key": "alhamdulillah",
            "title": "الحمد لله",
            "subtitle": "الحمد لله تملأ الميزان، وبالشكر تزيد النعم",
            "target": 33,
        },
        {
            "key": "allahu_akbar",
            "title": "الله أكبر",
            "subtitle": "تُجدد اليقين وتُهون صعوبات اليوم والمذاكرة",
            "target": 34,
        },
        {
            "key": "hawqala",
            "title": "لا حول ولا قوة إلا بالله",
            "subtitle": "كنز من كنوز الجنة، وعون على كل تعب وضغط",
            "target": 33,
        },
        {
            "key": "salawat",
            "title": "اللهم صلِّ وسلم على نبينا محمد",
            "subtitle": "عشر صلوات من الله على مَن صلى عليه مرة واحدة",
            "target": 10,
        },
    )

    @staticmethod
    def _combine_date_time_iso(
        plan_date: str, hhmm: str, offset_minutes: int
    ) -> str:
        """Build an ISO-8601 timestamp from YYYY-MM-DD, HH:MM, and local offset minutes."""
        hh_str, mm_str = (hhmm.strip().split(":") + ["00"])[:2]
        hour = max(0, min(23, int(hh_str)))
        minute = max(0, min(59, int(mm_str)))
        sign = "+" if offset_minutes >= 0 else "-"
        abs_m = abs(offset_minutes)
        tz_str = f"{sign}{abs_m // 60:02d}:{abs_m % 60:02d}"
        return f"{plan_date}T{hour:02d}:{minute:02d}:00{tz_str}"

    def user_local_date(self, user_id: str) -> str:
        """Return YYYY-MM-DD for the user's configured timezone offset."""
        user = self.get_user(user_id)
        offset = int((user or {}).get("timezone_offset_minutes", 120) or 120)
        local_dt = datetime.now(timezone.utc) + timedelta(minutes=offset)
        return local_dt.date().isoformat()

    @staticmethod
    def _format_plan_row(row: dict[str, Any]) -> dict[str, Any]:
        return {
            **row,
            "remind_enabled": bool(row.get("remind_enabled", 0)),
            "is_done": bool(row.get("is_done", 0)),
        }

    def list_all_daily_plan_items(self, user_id: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                """
                SELECT * FROM daily_plan_items
                WHERE user_id = ?
                ORDER BY plan_date ASC, position ASC, created_at ASC
                """,
                (user_id,),
            ).fetchall()
        return [self._format_plan_row(r) for r in rows]

    def list_daily_plan_items(
        self, user_id: str, plan_date: str
    ) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                """
                SELECT * FROM daily_plan_items
                WHERE user_id = ? AND plan_date = ?
                ORDER BY position ASC, created_at ASC
                """,
                (user_id, plan_date),
            ).fetchall()
        return [self._format_plan_row(r) for r in rows]

    def save_daily_plan_items(
        self,
        *,
        user_id: str,
        plan_date: str,
        items: list[dict[str, Any]],
        timezone_offset_minutes: int | None = None,
    ) -> dict[str, Any]:
        user = self.get_user(user_id)
        if not user:
            raise ValueError("User not found")
        offset = (
            timezone_offset_minutes
            if timezone_offset_minutes is not None
            else int(user.get("timezone_offset_minutes", 120) or 120)
        )
        existing_rows = self.list_daily_plan_items(user_id, plan_date)
        existing_by_id = {r["id"]: r for r in existing_rows}

        incoming_ids: set[str] = set()
        for raw in items:
            if raw.get("id"):
                incoming_ids.add(str(raw["id"]))

        # Delete removed items + their synced reminders cleanly
        for old_id, old_row in existing_by_id.items():
            if old_id not in incoming_ids:
                if old_row.get("reminder_id"):
                    self.delete_reminder(str(old_row["reminder_id"]))
                with self._conn() as conn:
                    conn.execute(
                        "DELETE FROM daily_plan_items WHERE id = ? AND user_id = ?",
                        (old_id, user_id),
                    )

        now = utc_now_iso()
        saved_items: list[dict[str, Any]] = []
        synced_reminders: list[dict[str, Any]] = []

        for idx, raw in enumerate(items):
            details = str(raw.get("details", "")).strip()
            if not details:
                continue
            category = str(raw.get("category") or "عام").strip() or "عام"
            remind_at = (
                str(raw["remind_at_time"]).strip()
                if raw.get("remind_at_time")
                else None
            )
            remind_enabled = bool(raw.get("remind_enabled", True)) and bool(
                remind_at
            )
            is_done = bool(raw.get("is_done", False))
            item_id = str(raw.get("id") or "").strip() or str(uuid.uuid4())
            existing = existing_by_id.get(item_id)
            reminder_id = existing.get("reminder_id") if existing else None

            rem_title = f"{category}: {details}"
            if len(rem_title) > 240:
                rem_title = rem_title[:237] + "..."

            if remind_enabled and remind_at:
                due_at_iso = self._combine_date_time_iso(
                    plan_date, remind_at, offset
                )
                rem_obj = None
                if reminder_id:
                    rem_obj = self.update_reminder(
                        str(reminder_id),
                        title=rem_title,
                        due_at=due_at_iso,
                        notes="من قائمتك اليومية 📋",
                    )
                if rem_obj is None:
                    rem_obj = self.create_reminder(
                        user_id=user_id,
                        title=rem_title,
                        due_at=due_at_iso,
                        notes="من قائمتك اليومية 📋",
                    )
                reminder_id = rem_obj["id"]
                if is_done and rem_obj.get("status") != "done":
                    rem_obj = (
                        self.apply_reminder_action(reminder_id, "done")
                        or rem_obj
                    )
                synced_reminders.append(rem_obj)
            elif reminder_id:
                self.delete_reminder(str(reminder_id))
                reminder_id = None

            created_at = existing["created_at"] if existing else now
            with self._conn() as conn:
                if existing:
                    conn.execute(
                        """
                        UPDATE daily_plan_items
                        SET category = ?, details = ?, remind_at_time = ?,
                            remind_enabled = ?, reminder_id = ?, is_done = ?,
                            position = ?, updated_at = ?
                        WHERE id = ? AND user_id = ?
                        """,
                        (
                            category,
                            details,
                            remind_at,
                            1 if remind_enabled else 0,
                            reminder_id,
                            1 if is_done else 0,
                            idx,
                            now,
                            item_id,
                            user_id,
                        ),
                    )
                else:
                    conn.execute(
                        """
                        INSERT INTO daily_plan_items (
                            id, user_id, plan_date, category, details,
                            remind_at_time, remind_enabled, reminder_id,
                            is_done, position, created_at, updated_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            item_id,
                            user_id,
                            plan_date,
                            category,
                            details,
                            remind_at,
                            1 if remind_enabled else 0,
                            reminder_id,
                            1 if is_done else 0,
                            idx,
                            created_at,
                            now,
                        ),
                    )

            saved_items.append(
                {
                    "id": item_id,
                    "user_id": user_id,
                    "plan_date": plan_date,
                    "category": category,
                    "details": details,
                    "remind_at_time": remind_at,
                    "remind_enabled": remind_enabled,
                    "reminder_id": reminder_id,
                    "is_done": is_done,
                    "position": idx,
                    "created_at": created_at,
                    "updated_at": now,
                }
            )

        return {
            "plan_date": plan_date,
            "items": saved_items,
            "synced_reminders": synced_reminders,
        }

    def toggle_daily_plan_item_done(
        self, user_id: str, item_id: str, is_done: bool
    ) -> dict[str, Any] | None:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM daily_plan_items WHERE id = ? AND user_id = ?",
                (item_id, user_id),
            ).fetchone()
            if not row:
                return None
            now = utc_now_iso()
            conn.execute(
                "UPDATE daily_plan_items SET is_done = ?, updated_at = ? WHERE id = ?",
                (1 if is_done else 0, now, item_id),
            )
            rem_id = row.get("reminder_id")
        if rem_id and is_done:
            self.apply_reminder_action(str(rem_id), "done")
        with self._conn() as conn:
            updated = conn.execute(
                "SELECT * FROM daily_plan_items WHERE id = ?",
                (item_id,),
            ).fetchone()
        return self._format_plan_row(updated) if updated else None

    def get_daily_azkar(self, user_id: str, plan_date: str) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                """
                SELECT zekr_key, count, target
                FROM daily_azkar_counts
                WHERE user_id = ? AND plan_date = ?
                """,
                (user_id, plan_date),
            ).fetchall()
        counts_map = {str(r["zekr_key"]): int(r["count"]) for r in rows}
        out: list[dict[str, Any]] = []
        for entry in self._DEFAULT_AZKAR:
            cnt = counts_map.get(entry["key"], 0)
            target = int(entry["target"])
            out.append(
                {
                    "key": entry["key"],
                    "title": entry["title"],
                    "subtitle": entry["subtitle"],
                    "count": cnt,
                    "target": target,
                    "is_completed": cnt >= target,
                }
            )
        return out

    def tap_daily_zekr(
        self,
        *,
        user_id: str,
        plan_date: str,
        zekr_key: str,
        increment: int = 1,
        reset: bool = False,
    ) -> list[dict[str, Any]]:
        meta = next((z for z in self._DEFAULT_AZKAR if z["key"] == zekr_key), None)
        if not meta:
            raise ValueError("Unknown zekr key")
        target = int(meta["target"])
        now = utc_now_iso()
        with self._conn() as conn:
            existing = conn.execute(
                """
                SELECT id, count FROM daily_azkar_counts
                WHERE user_id = ? AND plan_date = ? AND zekr_key = ?
                """,
                (user_id, plan_date, zekr_key),
            ).fetchone()
            if existing:
                next_count = (
                    0 if reset else max(0, int(existing["count"]) + increment)
                )
                conn.execute(
                    "UPDATE daily_azkar_counts SET count = ?, updated_at = ? WHERE id = ?",
                    (next_count, now, existing["id"]),
                )
            else:
                next_count = 0 if reset else max(0, increment)
                conn.execute(
                    """
                    INSERT INTO daily_azkar_counts (
                        id, user_id, plan_date, zekr_key, count, target, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        str(uuid.uuid4()),
                        user_id,
                        plan_date,
                        zekr_key,
                        next_count,
                        target,
                        now,
                    ),
                )
        return self.get_daily_azkar(user_id, plan_date)

    # --- Prayer Times Settings & Notification Synchronization ---
    def get_prayer_settings(self, user_id: str) -> dict[str, Any]:
        with self._conn() as conn:
            row = conn.execute(
                "SELECT * FROM prayer_settings WHERE user_id = ?",
                (user_id,),
            ).fetchone()
        if not row:
            return {
                "user_id": user_id,
                "city_name": "القاهرة",
                "latitude": 30.0444,
                "longitude": 31.2357,
                "method": "egypt",
                "notify_enabled": False,
                "lead_minutes": 0,
                "enabled_prayers": ["fajr", "dhuhr", "asr", "maghrib", "isha"],
            }
        try:
            prayers = json.loads(str(row.get("enabled_prayers_json") or "[]"))
        except Exception:
            prayers = ["fajr", "dhuhr", "asr", "maghrib", "isha"]
        return {
            "user_id": user_id,
            "city_name": row.get("city_name") or "القاهرة",
            "latitude": float(row.get("latitude", 30.0444)),
            "longitude": float(row.get("longitude", 31.2357)),
            "method": row.get("method") or "egypt",
            "notify_enabled": bool(row.get("notify_enabled", 0)),
            "lead_minutes": int(row.get("lead_minutes", 0)),
            "enabled_prayers": [str(p) for p in prayers],
        }

    def save_prayer_settings(
        self,
        *,
        user_id: str,
        city_name: str,
        latitude: float,
        longitude: float,
        method: str,
        notify_enabled: bool,
        lead_minutes: int,
        enabled_prayers: list[str],
    ) -> dict[str, Any]:
        now = utc_now_iso()
        allowed = {"fajr", "dhuhr", "asr", "maghrib", "isha"}
        clean_prayers = [p for p in enabled_prayers if p in allowed]
        prayers_json = json.dumps(clean_prayers, ensure_ascii=False)
        with self._conn() as conn:
            existing = conn.execute(
                "SELECT user_id FROM prayer_settings WHERE user_id = ?",
                (user_id,),
            ).fetchone()
            if existing:
                conn.execute(
                    """
                    UPDATE prayer_settings
                    SET city_name = ?, latitude = ?, longitude = ?, method = ?,
                        notify_enabled = ?, lead_minutes = ?, enabled_prayers_json = ?, updated_at = ?
                    WHERE user_id = ?
                    """,
                    (
                        city_name,
                        latitude,
                        longitude,
                        method,
                        1 if notify_enabled else 0,
                        lead_minutes,
                        prayers_json,
                        now,
                        user_id,
                    ),
                )
            else:
                conn.execute(
                    """
                    INSERT INTO prayer_settings (
                        user_id, city_name, latitude, longitude, method,
                        notify_enabled, lead_minutes, enabled_prayers_json, updated_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        user_id,
                        city_name,
                        latitude,
                        longitude,
                        method,
                        1 if notify_enabled else 0,
                        lead_minutes,
                        prayers_json,
                        now,
                    ),
                )
        return self.get_prayer_settings(user_id)

    def sync_prayer_reminders(
        self, user_id: str, now_utc: datetime | None = None
    ) -> list[dict[str, Any]]:
        """Keep upcoming today + tomorrow prayer reminders synced cleanly with Push/Cron."""
        from .services.prayer_service import calculate_prayer_times

        user = self.get_user(user_id)
        if not user:
            return []
        settings = self.get_prayer_settings(user_id)
        now = now_utc or datetime.now(timezone.utc)

        # Clear un-sent prayer reminders first so schedule reflects latest settings cleanly
        with self._conn() as conn:
            conn.execute(
                """
                DELETE FROM reminders
                WHERE user_id = ? AND source_tag LIKE 'prayer:%'
                  AND status IN ('pending', 'snoozed') AND push_sent_at IS NULL
                """,
                (user_id,),
            )

        if not settings["notify_enabled"]:
            return []

        offset = int(user.get("timezone_offset_minutes", 120) or 120)
        tz_obj = timezone(timedelta(minutes=offset))
        now_local = now.astimezone(tz_obj)
        enabled_set = set(settings["enabled_prayers"])
        lead_mins = int(settings["lead_minutes"])
        city = settings["city_name"]

        with self._conn() as conn:
            existing_tags = {
                str(r["source_tag"])
                for r in conn.execute(
                    "SELECT source_tag FROM reminders WHERE user_id = ? AND source_tag LIKE 'prayer:%'",
                    (user_id,),
                ).fetchall()
                if r.get("source_tag")
            }

        created: list[dict[str, Any]] = []
        for delta in (0, 1):
            target_date = now_local.date() + timedelta(days=delta)
            timings = calculate_prayer_times(
                target_date=target_date,
                latitude=settings["latitude"],
                longitude=settings["longitude"],
                timezone_offset_minutes=offset,
                method=settings["method"],
            )
            for item in timings:
                key = item["key"]
                if not item["notifiable"] or key not in enabled_set:
                    continue
                tag = f"prayer:{target_date.isoformat()}:{key}"
                if tag in existing_tags:
                    continue
                prayer_dt = datetime.fromisoformat(str(item["iso"]))
                notify_dt = prayer_dt - timedelta(minutes=lead_mins)
                if notify_dt <= now_local:
                    continue
                title = (
                    f"🕌 بعد {lead_mins} د: أذان {item['name_ar']} ({item['time_12']})"
                    if lead_mins > 0
                    else f"🕌 حان الآن موعد صلاة {item['name_ar']} ({city})"
                )
                rem_id = str(uuid.uuid4())
                now_iso = utc_now_iso()
                with self._conn() as conn:
                    conn.execute(
                        """
                        INSERT INTO reminders (
                            id, user_id, title, due_at, notes, status,
                            snooze_count, pass_count, followup_sent,
                            source_tag, created_at, updated_at
                        )
                        VALUES (?, ?, ?, ?, ?, 'pending', 0, 0, 0, ?, ?, ?)
                        """,
                        (
                            rem_id,
                            user_id,
                            title,
                            notify_dt.isoformat(),
                            f"مواقيت الصلاة — {city} 🕌",
                            tag,
                            now_iso,
                            now_iso,
                        ),
                    )
                created_rem = self.get_reminder(rem_id)
                if created_rem:
                    created.append(created_rem)
        return created

    def list_users_with_prayer_notifications(self) -> list[str]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT user_id FROM prayer_settings WHERE notify_enabled = 1"
            ).fetchall()
        return [str(r["user_id"]) for r in rows]

    def delete_user_account(self, user_id: str) -> bool:
        if not self.get_user(user_id):
            return False
        with self._conn() as conn:
            conn.execute(
                "DELETE FROM user_blocks WHERE blocker_id = ? OR blocked_id = ?",
                (user_id, user_id),
            )
            conn.execute(
                "DELETE FROM user_reports WHERE reporter_id = ? OR reported_id = ?",
                (user_id, user_id),
            )
            conn.execute(
                "DELETE FROM friendships WHERE requester_id = ? OR addressee_id = ?",
                (user_id, user_id),
            )
            conn.execute(
                "DELETE FROM contact_messages WHERE user_id = ?",
                (user_id,),
            )
            cur = conn.execute("DELETE FROM users WHERE id = ?", (user_id,))
            return cur.rowcount > 0
