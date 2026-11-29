#!/usr/bin/env bash
# Отправка алерта с сервера на почту (через SMTP Beget).
# Использование: salutok-alert.sh "Тема" "Текст сообщения"
set -euo pipefail

ENV_FILE="${SALUTOK_ALERT_ENV:-/etc/salutok/alert.env}"
# shellcheck source=/dev/null
if [ -r "$ENV_FILE" ]; then
    set -a          # экспортировать всё, что объявлено в файле
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
fi

SUBJECT="${1:?нужна тема}"
BODY="${2:-}"

python3 - "$SUBJECT" "$BODY" <<'PY'
import os, smtplib, ssl, sys
from email.message import EmailMessage

subject, body = sys.argv[1], sys.argv[2]
host = os.environ.get("SMTP_HOST", "smtp.beget.com")
port = int(os.environ.get("SMTP_PORT", "465"))
user = os.environ["SMTP_USER"]
pwd = os.environ["SMTP_PASS"]
sender = os.environ.get("MAIL_FROM", user)
to = os.environ["MAIL_TO"]

m = EmailMessage()
m["From"] = f"SalutOk monitor <{sender}>"
m["To"] = to
m["Subject"] = f"[SalutOk] {subject}"
m.set_content(body)

ctx = ssl.create_default_context()
with smtplib.SMTP_SSL(host, port, timeout=30, context=ctx) as s:
    s.login(user, pwd)
    s.send_message(m)
print(f"alert sent: {subject}")
PY
