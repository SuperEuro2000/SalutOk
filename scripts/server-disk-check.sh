#!/usr/bin/env bash
# Проверка ресурсов сервера: диск, журнал, срок действия TLS-сертификата.
# При превышении порога — письмо (не чаще раза в сутки на один и тот же уровень).
set -uo pipefail

WARN_PCT="${DISK_WARN_PCT:-80}"
CRIT_PCT="${DISK_CRIT_PCT:-90}"
DOMAIN="${LEMMY_DOMAIN:-lemmy.salutok.ru}"
STATE_DIR=/var/lib/salutok
STATE_FILE="$STATE_DIR/disk-alert.last"
ALERT=/usr/local/bin/salutok-alert.sh
HOST="$(hostname -s)"

mkdir -p "$STATE_DIR"

alert() {
    local subject="$1" body="$2"
    echo "$(date -Is) ALERT: $subject | $body"
    "$ALERT" "$subject" "$body" || echo "не удалось отправить письмо" >&2
}

# не спамим: один алерт на уровень в сутки
should_alert() {
    local level="$1"
    local now last_level last_ts
    now=$(date +%s)
    if [ -f "$STATE_FILE" ]; then
        read -r last_level last_ts < "$STATE_FILE" || true
        if [ "${last_level:-}" = "$level" ] && [ $((now - ${last_ts:-0})) -lt 86400 ]; then
            return 1
        fi
    fi
    echo "$level $now" > "$STATE_FILE"
    return 0
}

problems=()

# ── диск ──────────────────────────────────────────────────────────
usage=$(df --output=pcent / | tail -1 | tr -dc '0-9')
available=$(df -h / | tail -1 | awk '{print $4}')
total=$(df -h / | tail -1 | awk '{print $2}')

if [ "$usage" -ge "$CRIT_PCT" ]; then
    problems+=("КРИТИЧНО: диск занят на ${usage}% (свободно ${available} из ${total})")
    [ "$(should_alert crit)" ] && alert "Диск $HOST: ${usage}%" \
        "Диск на $HOST занят на ${usage}%. Свободно ${available} из ${total}.
Проверить: du -sh /home/salutok/.local/share/containers/storage/volumes/pictrs-data"
elif [ "$usage" -ge "$WARN_PCT" ]; then
    problems+=("ВНИМАНИЕ: диск занят на ${usage}%")
    [ "$(should_alert warn)" ] && alert "Диск $HOST: ${usage}%" \
        "Диск на $HOST занят на ${usage}%. Свободно ${available} из ${total}."
fi

# ── TLS-сертификат ────────────────────────────────────────────────
if command -v openssl >/dev/null; then
    if ! echo | timeout 15 openssl s_client -connect "${DOMAIN}:443" -servername "$DOMAIN" 2>/dev/null \
        | openssl x509 -checkend 1209600 -noout >/dev/null 2>&1; then
        problems+=("Сертификат $DOMAIN истекает в течение 14 дней или недоступен")
        [ "$(should_alert cert)" ] && alert "Сертификат $DOMAIN" \
            "Сертификат для $DOMAIN истекает в ближайшие 14 дней либо TLS не отвечает.
Caddy должен обновлять автоматически — проверить: journalctl -u user@$(id -u salutok).service | grep -i acme"
    fi
fi

# ── журнал systemd ────────────────────────────────────────────────
journal_size=$(journalctl --disk-usage 2>/dev/null | grep -oE '[0-9.]+[MG]' | head -1)
if [ -n "$journal_size" ]; then
    printf '%s\n' "journal: $journal_size"
fi

if [ ${#problems[@]} -eq 0 ]; then
    echo "$(date -Is) OK: диск ${usage}%, свободно ${available}, сертификат в порядке"
else
    printf '%s\n' "${problems[@]}"
fi
