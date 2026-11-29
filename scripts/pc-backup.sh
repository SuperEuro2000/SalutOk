#!/usr/bin/env bash
# Бэкап Lemmy с сервера на домашний ПК (Mac). Запускается НА ПК.
# Модель "pull": ПК сам забирает данные с сервера, сервер не имеет доступа к ПК.
#
# Запуск вручную:   ./pc-backup.sh
# По расписанию:    launchd (см. docs/backup.md)
#
# Переменные (можно переопределить):
#   SALUTOK_SERVER  — SSH-адрес сервера   (по умолчанию admin@155.212.222.243)
#   SALUTOK_REPO    — каталог репозитория (по умолчанию ~/Backups/salutok)
set -euo pipefail

# launchd не наследует PATH из шелла — restic живёт в /opt/homebrew/bin
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

SERVER="${SALUTOK_SERVER:-admin@155.212.222.243}"
REPO="${SALUTOK_REPO:-$HOME/Backups/salutok}"
WORK="${SALUTOK_WORK:-$HOME/Backups/work}"
PASS_FILE="${RESTIC_PASSWORD_FILE:-$HOME/.config/salutok/restic.pass}"

export RESTIC_REPOSITORY="$REPO"
export RESTIC_PASSWORD_FILE="$PASS_FILE"

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }

# «Мёртвый переключатель»: если бэкап не прошёл — сервис мониторинга пришлёт тревогу.
# Поддерживаются: healthchecks.io (ping, ping/start, ping/fail) и
# UptimeRobot Heartbeat (простой ping). URL берётся из HEALTHCHECK_URL
# или из файла ~/.config/salutok/healthcheck.url.
HC="${HEALTHCHECK_URL:-}"
HC_FILE="$HOME/.config/salutok/healthcheck.url"
if [ -z "$HC" ] && [ -r "$HC_FILE" ]; then
    HC="$(tr -d '\n' < "$HC_FILE")"
fi
HC_SUFFIX=0
case "$HC" in
    *hc-ping.com*) HC_SUFFIX=1 ;;   # healthchecks.io понимает /start и /fail
esac

ping_url() { [ -n "$HC" ] && curl -fsS -m 10 "$1" >/dev/null 2>&1 || true; }
ping_start() { [ "$HC_SUFFIX" = 1 ] && ping_url "$HC/start"; return 0; }
ping_ok()    { [ -n "$HC" ] && ping_url "$HC"; return 0; }
ping_fail()  { [ "$HC_SUFFIX" = 1 ] && ping_url "$HC/fail"; return 0; }

ping_fail_on_error() {
    local rc=$?
    if [ "$rc" -ne 0 ]; then ping_fail; fi
}
trap ping_fail_on_error EXIT

[ -r "$PASS_FILE" ] || { log "ОШИБКА: нет файла пароля restic: $PASS_FILE"; exit 1; }

mkdir -p "$REPO" "$WORK"
STAMP="$(date +%F)"

ping_start

log "[1/5] pg_dump с $SERVER"
# Пароль БД не нужен: внутри контейнера postgres доверяет локальному сокету
ssh -o BatchMode=yes "$SERVER" \
  'sudo -n runuser -u salutok -- env XDG_RUNTIME_DIR=/run/user/$(id -u salutok) \
     sh -c "cd / && podman exec postgres pg_dump -U lemmy -d lemmy"' \
  | gzip > "$WORK/lemmy-$STAMP.sql.gz"

# Проверка, что дамп не пустой и валидный gzip
gzip -t "$WORK/lemmy-$STAMP.sql.gz"
[ "$(stat -f%z "$WORK/lemmy-$STAMP.sql.gz")" -gt 1000 ] || { log "ОШИБКА: дамп подозрительно мал"; exit 1; }

log "[2/5] синхронизация медиа (pict-rs)"
rsync -a --delete --rsync-path="sudo rsync" \
  -e 'ssh -o BatchMode=yes' \
  "$SERVER:/home/salutok/.local/share/containers/storage/volumes/pictrs-data/_data/" \
  "$WORK/pictrs/"

log "[3/5] конфиги (/etc/lemmy)"
mkdir -p "$WORK/config"
ssh -o BatchMode=yes "$SERVER" 'sudo tar -C /etc -czf - lemmy' | tar -C "$WORK/config" -xzf -

log "[4/5] restic backup → $REPO"
restic cat config >/dev/null 2>&1 || { log "инициализация репозитория"; restic init; }
restic backup --tag lemmy --host "$(hostname -s)" "$WORK"

log "[5/5] retention"
restic forget --tag lemmy \
  --keep-daily "${KEEP_DAILY:-7}" \
  --keep-weekly "${KEEP_WEEKLY:-4}" \
  --keep-monthly "${KEEP_MONTHLY:-6}" \
  --prune

# Раз в неделю — проверка целостности (по воскресеньям)
if [ "$(date +%u)" = "7" ]; then
  log "[+] еженедельная проверка целостности"
  restic check --read-data-subset=10%
fi

# Чистим старые локальные дампы (restic хранит всё в снапшотах)
find "$WORK" -name 'lemmy-*.sql.gz' -type f -print0 \
  | xargs -0 ls -t 2>/dev/null | sed '1,3d' \
  | while IFS= read -r f; do rm -f "$f"; done

ping_ok
log "OK: бэкап завершён"
restic snapshots --tag lemmy --compact | tail -3
