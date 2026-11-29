#!/usr/bin/env bash
# Smoke-тест инстанса Lemmy (фаза 5): сайт, API, федерация.
# Использование: ./health-check.sh [домен] [локальный_пользователь]
set -u

DOMAIN="${1:-lemmy.salutok.ru}"
USER_NAME="${2:-}"
FAIL=0

check() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then
        echo "OK   $desc"
    else
        echo "FAIL $desc"
        FAIL=1
    fi
}

json_check() {
    local desc="$1" url="$2" accept="${3:-application/json}"
    check "$desc" bash -c \
        "curl -fsS -H 'Accept: $accept' '$url' | python3 -c 'import json,sys; json.load(sys.stdin)'"
}

check "HTTPS отвечает (HTML)" curl -fsS "https://$DOMAIN/"
json_check "API /api/v3/site" "https://$DOMAIN/api/v3/site"
json_check "nodeinfo" "https://$DOMAIN/nodeinfo/2.1"
if [[ -n "$USER_NAME" ]]; then
    json_check "ActivityPub по Accept-заголовку (/u/$USER_NAME)" \
        "https://$DOMAIN/u/$USER_NAME" "application/activity+json"
    json_check "webfinger" \
        "https://$DOMAIN/.well-known/webfinger?resource=acct:$USER_NAME@$DOMAIN"
fi

exit "$FAIL"
