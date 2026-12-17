"""Verification email delivery; local development links only without SMTP."""
import logging
import smtplib
from email.message import EmailMessage
from urllib.parse import urlencode, urlsplit
from config import BASE_URL, SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASSWORD, SMTP_FROM, SMTP_USE_TLS

def send_verification(email, token):
    link = BASE_URL + "/verify?" + urlencode({"token": token})
    if not SMTP_HOST:
        if urlsplit(BASE_URL).hostname not in ("localhost", "127.0.0.1", "::1"):
            raise RuntimeError("SMTP required outside local development")
        logging.info("Local verification: %s", link)
        return False, link
    msg = EmailMessage()
    msg["Subject"] = "Graveloop — confirm your email"
    msg["From"] = SMTP_FROM
    msg["To"] = email
    msg.set_content("Confirm your Graveloop email: " + link)
    with smtplib.SMTP(SMTP_HOST, SMTP_PORT, timeout=15) as smtp:
        if SMTP_USE_TLS:
            smtp.starttls()
        if SMTP_USER:
            smtp.login(SMTP_USER, SMTP_PASSWORD)
        smtp.send_message(msg)
    return True, None
