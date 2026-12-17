"""
Cycle App — сайт с регистрацией, верификацией почты и скачиванием установщика.

Запуск:
    cd site
    pip install -r requirements.txt
    python app.py          # затем откройте http://127.0.0.1:5000

Без SMTP сайт работает в dev-режиме: ссылка подтверждения печатается в консоль
и показывается на странице. Настройки — в файле .env (см. .env.example).
"""

import logging
import re
import secrets
import time
from datetime import timedelta

from flask import (Flask, abort, jsonify, render_template, request, send_file,
                   send_from_directory, session)
from werkzeug.utils import secure_filename

import db
from config import (BASE_DIR, DOWNLOAD_DIR, INSTALLER_FILENAME,
                    PASSWORD_MIN_LENGTH, REGISTER_COOLDOWN_SECONDS, SECRET_KEY,
                    SMTP_HOST)
from mailer import send_verification

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(name)s: %(message)s",
)
log = logging.getLogger("cycle.app")

app = Flask(
    __name__,
    template_folder=str(BASE_DIR / "templates"),
    static_folder=None,  # статику раздаём вручную из каталога сайта
)
app.config["SECRET_KEY"] = SECRET_KEY
app.config["PERMANENT_SESSION_LIFETIME"] = timedelta(days=30)
app.config["SESSION_COOKIE_SAMESITE"] = "Lax"
app.json.ensure_ascii = False  # чтобы в ответах API был читаемый русский текст

EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]{2,}$")

# Простейший анти-спам: время последней регистрации / повторного письма с IP.
_last_action: dict[str, float] = {}

# Файлы, которые сайт отдаёт как статику (только их, ничего лишнего).
ALLOWED_STATIC = {"index.html","ru.html","game.html","world.html","hardware.html","journal.html","support.html","download.html","styles.css","script.js","auth.js","assets/logo.png","assets/logo.svg","assets/ride0.png","assets/ride1.png","assets/world0.png","assets/world1.png"}


# --- Статика и главная страница ------------------------------------------------

@app.get("/")
def index():
    return send_from_directory(BASE_DIR, "index.html")


@app.get("/<path:filename>")
def static_files(filename: str):
    if filename not in ALLOWED_STATIC or not (BASE_DIR / filename).is_file():
        abort(404)
    return send_from_directory(BASE_DIR, filename)


# --- Регистрация и верификация ---------------------------------------------------

def _throttle(ip: str) -> bool:
    """Возвращает True, если с IP слишком рано делать повторное действие."""
    now = time.time()
    if now - _last_action.get(ip, 0) < REGISTER_COOLDOWN_SECONDS:
        return True
    _last_action[ip] = now
    return False


USERNAME_RE = re.compile(r"^[A-Za-z0-9_]{3,20}$")


@app.post("/api/register")
def api_register():
    data = request.get_json(silent=True) or {}
    email = (data.get("email") or "").strip().lower()
    username = (data.get("username") or "").strip().lower()
    password = data.get("password") or ""

    if not EMAIL_RE.match(email):
        return jsonify(ok=False, error="Похоже, адрес почты неверный."), 400
    if not USERNAME_RE.match(username):
        return jsonify(ok=False,
                       error="Имя пользователя: 3–20 символов, латиница, цифры, нижнее подчёркивание."), 400
    if len(password) < PASSWORD_MIN_LENGTH:
        return jsonify(ok=False,
                       error=f"Пароль должен быть не короче {PASSWORD_MIN_LENGTH} символов."), 400

    ip = request.remote_addr or "?"
    if _throttle(ip):
        return jsonify(ok=False,
                       error="Слишком часто. Подождите немного и попробуйте снова."), 429

    if db.get_user_by_email(email):
        return jsonify(ok=False, error="Пользователь с такой почтой уже зарегистрирован."), 409
    if db.get_user_by_username_or_email(username):
        return jsonify(ok=False, error="Такое имя пользователя уже занято."), 409

    token = secrets.token_urlsafe(32)
    db.create_user(email, username, password, token)
    sent, dev_link = send_verification(email, token)

    response = {
        "ok": True,
        "message": "Письмо с подтверждением отправлено — проверьте почту.",
        "dev_mode": not bool(SMTP_HOST),
    }
    if not SMTP_HOST and dev_link:
        response["dev_link"] = dev_link
    return jsonify(response), 200


@app.post("/api/resend")
def api_resend():
    """Повторная отправка письма (например, если первое потерялось)."""
    data = request.get_json(silent=True) or {}
    email = (data.get("email") or "").strip().lower()

    if not EMAIL_RE.match(email):
        return jsonify(ok=False, error="Похоже, адрес почты неверный."), 400

    user = db.get_user_by_email(email)
    if not user:
        return jsonify(ok=False, error="Пользователь с такой почтой не найден."), 404
    if user["status"] == "verified":
        return jsonify(ok=False, error="Почта уже подтверждена — просто войдите."), 400

    ip = request.remote_addr or "?"
    if _throttle(ip):
        return jsonify(ok=False,
                       error="Слишком часто. Подождите немного и попробуйте снова."), 429

    token = secrets.token_urlsafe(32)
    db.set_verify_token(email, token)
    _, dev_link = send_verification(email, token)

    response = {"ok": True, "message": "Письмо отправлено повторно — проверьте почту.",
                "dev_mode": not bool(SMTP_HOST)}
    if not SMTP_HOST and dev_link:
        response["dev_link"] = dev_link
    return jsonify(response), 200


@app.get("/verify")
def verify():
    token = (request.args.get("token") or "").strip()
    if not token:
        return render_template("verify.html", ok=False,
                               message="Ссылка не найдена. Откройте её целиком из письма.")

    user = db.get_user_by_token(token)
    if not user:
        return render_template("verify.html", ok=False,
                               message="Ссылка недействительна или устарела. "
                                       "Запросите письмо повторно со страницы входа.")

    db.mark_verified(user["id"])
    session.clear()
    session["user_id"] = user["id"]
    session.permanent = True
    log.info("Email %s подтверждён", user["email"])
    return render_template("verify.html", ok=True,
                           message="Почта подтверждена! Теперь можно скачать игру.")


# --- Вход / выход / текущее состояние ----------------------------------------------

@app.post("/api/login")
def api_login():
    data = request.get_json(silent=True) or {}
    login_value = (data.get("username_or_email") or data.get("email") or "").strip().lower()
    password = data.get("password") or ""

    user = db.check_password(login_value, password)
    if not user:
        return jsonify(ok=False, error="Неверное имя пользователя/почта или пароль."), 401
    if user["status"] != "verified":
        return jsonify(ok=False, error="Почта ещё не подтверждена — проверьте письмо."), 403

    session.clear()
    session["user_id"] = user["id"]
    session.permanent = True
    return jsonify(ok=True, email=user["email"], username=user.get("username")), 200


@app.post("/api/logout")
def api_logout():
    session.clear()
    return jsonify(ok=True), 200


@app.get("/api/me")
def api_me():
    user_id = session.get("user_id")
    if not user_id:
        return jsonify(logged_in=False), 200
    user = db.get_user_by_id(user_id)
    if not user:
        session.clear()
        return jsonify(logged_in=False), 200
    return jsonify(logged_in=True, email=user["email"],
                   verified=user["status"] == "verified"), 200


# --- Скачивание установщика ---------------------------------------------------------

def _find_installer() -> "Path | None":
    """Ищет установщик: сначала имя из конфига, затем самый свежий .exe/.zip."""
    named = DOWNLOAD_DIR / secure_filename(INSTALLER_FILENAME)
    if named.is_file():
        return named
    for pattern in ("*.exe", "*.zip", "*.msi"):
        files = sorted(DOWNLOAD_DIR.glob(pattern),
                       key=lambda p: p.stat().st_mtime, reverse=True)
        if files:
            return files[0]
    return None


@app.get("/api/installer-info")
def installer_info():
    """Что видит текущий пользователь: залогинен ли, подтверждена ли почта, есть ли файл."""
    user_id = session.get("user_id")
    user = db.get_user_by_id(user_id) if user_id else None
    installer = _find_installer()
    return jsonify(
        logged_in=bool(user),
        verified=bool(user and user["status"] == "verified"),
        available=bool(installer),
        name=installer.name if installer else None,
        size=installer.stat().st_size if installer else None,
    ), 200


@app.get("/api/download")
def download():
    """Отдаёт установщик только подтвердившим почту пользователям."""
    user_id = session.get("user_id")
    user = db.get_user_by_id(user_id) if user_id else None
    if not user:
        return jsonify(ok=False, error="Войдите, чтобы скачать игру."), 401
    if user["status"] != "verified":
        return jsonify(ok=False, error="Подтвердите почту, чтобы скачать игру."), 403

    installer = _find_installer()
    if not installer:
        return jsonify(ok=False, error="Установщик пока не загружен на сайт."), 404

    log.info("Скачивание установщика пользователем %s", user["email"])
    return send_file(installer, as_attachment=True, download_name=installer.name)


# Shared rider identity; game sessions are separate from browser cookies.
from collections import defaultdict, deque
from threading import Lock
_game_attempts = defaultdict(deque)
_game_lock = Lock()

def game_token():
    header = request.headers.get("Authorization", "")
    return header[7:] if header.startswith("Bearer ") else ""

@app.post("/api/game/login")
def game_login():
    ip = request.remote_addr or "?"
    with _game_lock:
        now = time.monotonic()
        for key in list(_game_attempts):
            if not _game_attempts[key] or _game_attempts[key][-1] < now-60:
                del _game_attempts[key]
        attempts = _game_attempts[ip]
        while attempts and attempts[0] < now-60:
            attempts.popleft()
        if len(attempts) >= 8:
            return jsonify(ok=False,error="Слишком много попыток. Подождите минуту."),429
        attempts.append(now)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return jsonify(ok=False,error="Invalid request"),400
    login, password = data.get("login"), data.get("password")
    if not isinstance(login,str) or not isinstance(password,str) or len(login)>254 or len(password)>256:
        return jsonify(ok=False,error="Invalid credentials"),400
    user = db.check_password(login.strip().lower(),password)
    if not user:
        return jsonify(ok=False,error="Неверный логин или пароль."),401
    if user["status"] != "verified":
        return jsonify(ok=False,error="Подтвердите почту на сайте."),403
    return jsonify(ok=True,token=db.issue_game_token(user["id"]),expires_in=86400,profile=db.rider_profile(user))

@app.route("/api/game/profile", methods=["GET","PATCH"])
def game_profile():
    user = db.game_user(game_token()) if game_token() else None
    if not user:
        return jsonify(ok=False,error="Войдите снова."),401
    if request.method == "PATCH":
        data = request.get_json(silent=True)
        name = data.get("display_name") if isinstance(data,dict) else None
        if not isinstance(name,str) or not 2 <= len(name.strip()) <= 32 or not name.strip().isprintable():
            return jsonify(ok=False,error="Имя: 2–32 символа."),400
        db.save_rider_profile(user["id"],name.strip())
    return jsonify(ok=True,profile=db.rider_profile(user))

@app.post("/api/game/logout")
def game_logout():
    if game_token():
        db.revoke_game_token(game_token())
    return jsonify(ok=True)

db.init_db()

if __name__ == "__main__":
    db.init_db()
    log.info("Graveloop site: http://127.0.0.1:5000")
    app.run(host="127.0.0.1", port=5000, debug=False)

