# 🌐 Сайт Graveloop (регистрация → верификация → скачивание)

Статическая визитка превращена в маленькое Flask-приложение: посетитель
регистрируется по почте, получает письмо со ссылкой подтверждения и только
после этого может скачать установщик игры.

## Запуск

```powershell
cd site
pip install -r requirements.txt
python app.py
```

Откройте **http://127.0.0.1:5000**.

## Как работает поток

1. Кнопка **«Скачать игру»** → открывается модальное окно «Вход / Регистрация».
2. После регистрации пользователю на почту уходит письмо со ссылкой
   `/verify?token=...` (токен живёт 24 часа).
3. Переход по ссылке подтверждает почту и **автоматически входит** в аккаунт.
4. Вход в аккаунт без подтверждённой почты невозможен — можно только
   отправить письмо ещё раз.
5. `/api/download` отдаёт установщик только залогиненным пользователям
   с подтверждённой почтой.

## Настройка SMTP (рассылка писем)

Скопируйте `.env.example` в `.env` и заполните свои SMTP-данные:

```ini
SMTP_HOST=smtp.yandex.ru      # или smtp.gmail.com
SMTP_PORT=587
SMTP_USER=you@yandex.ru
SMTP_PASSWORD=пароль_приложения
SMTP_FROM=Graveloop <you@yandex.ru>
```

Пока `SMTP_HOST` пустой, работает **dev-режим**: письмо не отправляется,
а ссылка подтверждения выводится в консоль сервера и показывается прямо
в форме регистрации. Удобно для локальной проверки всего потока.

## Где лежит установщик

Положите собранный в Godot файл (`build/windows/Gravel.exe`) в
[`downloads/`](downloads/README.md) под именем `CycleAppInstaller.exe`
(или любым другим — сервер возьмёт самый свежий `.exe`/`.zip`/`.msi`).

## Структура

```
site/
├── app.py              # Flask: регистрация, верификация, вход, скачивание
├── config.py           # настройки (SMTP, BASE_URL, токены)
├── db.py               # SQLite: пользователи и токены
├── mailer.py           # SMTP-отправка писем + dev-режим
├── templates/verify.html  # страница результата подтверждения
├── index.html          # визитка + модальное окно входа/регистрации
├── styles.css          # оформление (создан заново)
├── script.js           # интерактив: формы, скачивание, canvas-демо
├── downloads/          # сюда кладётся установщик
├── instance/           # runtime: users.db, secret_key (в git не попадает)
└── .env                # SMTP-секреты (в git не попадает)
```

## Тест полного потока

```powershell
cd site
python test_flow.py
```

Скрипт проверяет: регистрацию, выдачу dev-ссылки, подтверждение почты,
вход, запрет скачивания до подтверждения и успешное скачивание файла.

## Technical Cycling
The multi-page frontend from feature is integrated with Flask. Run through Flask, not file://. Installer files are never served as static assets. Account forms currently use Russian labels. Configure SMTP and HTTPS before public deployment.
