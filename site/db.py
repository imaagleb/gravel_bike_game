"""
Хранилище пользователей и токенов верификации (SQLite + threading.Lock).
"""

import sqlite3
import hashlib
import secrets
import threading
import time

from werkzeug.security import check_password_hash, generate_password_hash

from config import DB_PATH, TOKEN_TTL_HOURS

_LOCK = threading.Lock()

SCHEMA = """
CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    email TEXT NOT NULL UNIQUE COLLATE NOCASE,
    username TEXT,                                          -- отображаемое имя в игре
    password_hash TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',          -- pending | verified
    verify_token TEXT,
    verify_token_expires REAL,
    reset_token TEXT,                                     -- токен сброса пароля
    reset_token_expires REAL,                             -- истечение токена сброса
    created_at REAL NOT NULL,
    verified_at REAL
);
"""


def _connect():
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    with _LOCK:
        with _connect() as conn:
            conn.execute(SCHEMA)
            # Миграция для существующих баз: добавить колонки, если их нет.
            try:
                conn.execute("ALTER TABLE users ADD COLUMN reset_token TEXT")
            except sqlite3.OperationalError:
                pass  # колонка уже существует
            try:
                conn.execute("ALTER TABLE users ADD COLUMN reset_token_expires REAL")
            except sqlite3.OperationalError:
                pass  # колонка уже существует
            conn.execute('CREATE TABLE IF NOT EXISTS game_sessions (digest TEXT PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id), expires REAL NOT NULL)')
            conn.execute('CREATE TABLE IF NOT EXISTS rider_profiles (user_id INTEGER PRIMARY KEY REFERENCES users(id), display_name TEXT NOT NULL)')
            conn.commit()


def create_user(email: str, username: str | None, password: str, verify_token: str, reset_token: str | None = None) -> None:
    with _LOCK:
        with _connect() as conn:
            conn.execute(
                "INSERT INTO users (email, username, password_hash, status, verify_token, "
                "verify_token_expires, reset_token, reset_token_expires, created_at) VALUES (?, ?, ?, 'pending', ?, ?, ?, NULL, ?)",
                (email, username, generate_password_hash(password), verify_token,
                 time.time() + TOKEN_TTL_HOURS * 3600, reset_token, time.time()),
            )
            conn.commit()


def get_user_by_email(email: str):
    with _LOCK:
        with _connect() as conn:
            row = conn.execute(
                "SELECT * FROM users WHERE email = ? COLLATE NOCASE", (email,)
            ).fetchone()
            return dict(row) if row else None


def get_user_by_username_or_email(value: str):
    """Найти пользователя по имени или почте (для входа)."""
    with _LOCK:
        with _connect() as conn:
            row = conn.execute(
                "SELECT * FROM users WHERE username = ? COLLATE NOCASE "
                "OR email = ? COLLATE NOCASE LIMIT 1", (value, value)
            ).fetchone()
            return dict(row) if row else None


def get_user_by_id(user_id: int):
    with _LOCK:
        with _connect() as conn:
            row = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
            return dict(row) if row else None


def get_user_by_token(token: str):
    """Возвращает пользователя по валидному (не протухшему) токену верификации."""
    with _LOCK:
        with _connect() as conn:
            row = conn.execute(
                "SELECT * FROM users WHERE verify_token = ? AND verify_token_expires > ?",
                (token, time.time()),
            ).fetchone()
            return dict(row) if row else None


def mark_verified(user_id: int) -> None:
    with _LOCK:
        with _connect() as conn:
            conn.execute(
                "UPDATE users SET status = 'verified', verify_token = NULL, "
                "verify_token_expires = NULL, verified_at = ? WHERE id = ?",
                (time.time(), user_id),
            )
            conn.commit()


def set_verify_token(email: str, verify_token: str) -> None:
    """Новый токен для повторной отправки письма."""
    with _LOCK:
        with _connect() as conn:
            conn.execute(
                "UPDATE users SET verify_token = ?, verify_token_expires = ? "
                "WHERE email = ? COLLATE NOCASE",
                (verify_token, time.time() + TOKEN_TTL_HOURS * 3600, email),
            )
            conn.commit()


def check_password(value: str, password: str):
    """Проверка пароля по имени пользователя или почте; возвращает пользователя или None."""
    user = get_user_by_username_or_email(value)
    if user and check_password_hash(user["password_hash"], password):
        return user
    return None


def issue_game_token(user_id):
    token = secrets.token_urlsafe(32)
    with _LOCK, _connect() as conn:
        conn.execute("DELETE FROM game_sessions WHERE expires <= ?", (time.time(),))
        conn.execute("INSERT INTO game_sessions VALUES (?, ?, ?)", (hashlib.sha256(token.encode()).hexdigest(), user_id, time.time()+86400))
    return token

def game_user(token):
    with _LOCK, _connect() as conn:
        row = conn.execute("SELECT users.* FROM game_sessions JOIN users ON users.id=game_sessions.user_id WHERE digest=? AND expires>? AND status='verified'", (hashlib.sha256(token.encode()).hexdigest(), time.time())).fetchone()
        return dict(row) if row else None

def revoke_game_token(token):
    with _LOCK, _connect() as conn:
        conn.execute("DELETE FROM game_sessions WHERE digest=?", (hashlib.sha256(token.encode()).hexdigest(),))

def rider_profile(user):
    with _LOCK, _connect() as conn:
        row = conn.execute("SELECT display_name FROM rider_profiles WHERE user_id=?", (user["id"],)).fetchone()
    return {"id": user["id"], "username": user["username"], "display_name": row[0] if row else (user["username"] or "Rider")}

def save_rider_profile(user_id, name):
    with _LOCK, _connect() as conn:
        conn.execute("INSERT INTO rider_profiles VALUES (?, ?) ON CONFLICT(user_id) DO UPDATE SET display_name=excluded.display_name", (user_id,name))
