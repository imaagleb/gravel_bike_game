"""
Настройки сайта Cycle App.

Порядок приоритета: переменные окружения > файл .env > значения по умолчанию.
Все секреты (SMTP-пароль и т.п.) задаются через .env, а не в этом файле.
"""

import os
import secrets
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent


def _load_dotenv(path: Path) -> None:
    """Крошечный загрузчик .env без внешних зависимостей."""
    if not path.exists():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        key = key.strip()
        value = value.strip().strip('"').strip("'")
        os.environ.setdefault(key, value)


_load_dotenv(BASE_DIR / ".env")


def env(key: str, default: str = "") -> str:
    return os.environ.get(key, default).strip()


# --- Базовый адрес сайта --------------------------------------------------------
# В проде замените на реальный, например https://cycle-app.example.com
BASE_URL = env("BASE_URL", "http://127.0.0.1:5000").rstrip("/")

# --- Секретный ключ сессий Flask -------------------------------------------------
# Если не задан — генерируется один раз и сохраняется в instance/secret_key.
SECRET_KEY = env("SECRET_KEY")
if not SECRET_KEY:
    key_file = BASE_DIR / "instance" / "secret_key"
    key_file.parent.mkdir(parents=True, exist_ok=True)
    if key_file.exists():
        SECRET_KEY = key_file.read_text(encoding="utf-8").strip()
    else:
        SECRET_KEY = secrets.token_hex(32)
        key_file.write_text(SECRET_KEY, encoding="utf-8")

# --- SMTP (рассылка писем верификации) --------------------------------------------
# SMTP_HOST пустой => «dev-режим»: ссылка подтверждения выводится в консоль и
# возвращается в ответе API (удобно для проверки на локальном компьютере).
SMTP_HOST = env("SMTP_HOST", "")
SMTP_PORT = int(env("SMTP_PORT", "587"))
SMTP_USER = env("SMTP_USER", "")
SMTP_PASSWORD = env("SMTP_PASSWORD", "")
SMTP_FROM = env("SMTP_FROM", SMTP_USER or "Cycle App <noreply@cycle-app.local>")
SMTP_USE_TLS = env("SMTP_USE_TLS", "1") == "1"

# --- Регистрация ---------------------------------------------------------------------
TOKEN_TTL_HOURS = int(env("TOKEN_TTL_HOURS", "24"))
PASSWORD_MIN_LENGTH = 8
REGISTER_COOLDOWN_SECONDS = 30  # пауза между повторными регистрациями/письмами с одного IP

# --- Скачивание установщика --------------------------------------------------------------
DOWNLOAD_DIR = BASE_DIR / "downloads"
INSTALLER_FILENAME = env("INSTALLER_FILENAME", "CycleAppInstaller.exe")

# --- База данных -------------------------------------------------------------------------
DB_PATH = BASE_DIR / "instance" / "users.db"
