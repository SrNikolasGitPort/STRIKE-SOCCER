"""Envio de e-mail (códigos de verificação). Só biblioteca padrão.

Configure no servidor (variáveis de ambiente):
  SMTP_HOST, SMTP_PORT (587 = STARTTLS, 465 = SSL), SMTP_USER, SMTP_PASS, SMTP_FROM
Ex.: Gmail -> SMTP_HOST=smtp.gmail.com SMTP_PORT=587 SMTP_USER=seu@gmail.com SMTP_PASS=<senha de app>
Sem SMTP configurado o servidor responde "mail_off" e ninguém consegue verificar e-mail.
MAIL_TEST=1 (só testes) guarda as mensagens em OUTBOX em vez de enviar.
"""
import os
import smtplib
import ssl
import threading
from email.message import EmailMessage

OUTBOX = []


def configured():
    return os.environ.get("MAIL_TEST") == "1" or bool(os.environ.get("SMTP_HOST"))


def send(to, subject, body):
    if os.environ.get("MAIL_TEST") == "1":
        OUTBOX.append((to, subject, body))
        return True
    if not os.environ.get("SMTP_HOST"):
        return False
    threading.Thread(target=_send, args=(to, subject, body), daemon=True).start()
    return True


def _send(to, subject, body):
    try:
        host = os.environ["SMTP_HOST"]
        port = int(os.environ.get("SMTP_PORT", "587"))
        user = os.environ.get("SMTP_USER", "")
        msg = EmailMessage()
        msg["Subject"] = subject
        msg["From"] = os.environ.get("SMTP_FROM", user)
        msg["To"] = to
        msg.set_content(body)
        ctx = ssl.create_default_context()
        if port == 465:
            s = smtplib.SMTP_SSL(host, port, timeout=15, context=ctx)
        else:
            s = smtplib.SMTP(host, port, timeout=15)
            s.starttls(context=ctx)
        with s:
            if user:
                s.login(user, os.environ.get("SMTP_PASS", ""))
            s.send_message(msg)
    except Exception as e:   # nunca derruba o servidor; o log não inclui o endereço
        print("mailer: falha ao enviar (%s)" % type(e).__name__)
