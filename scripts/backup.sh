#!/usr/bin/env bash
# Бэкап Lemmy: pg_dump + том pict-rs + конфиги → restic (sftp на домашний ПК через NetBird).
# Запускается root'ом из systemd (lemmy-backup.timer). Настройки: /etc/lemmy-backup.env
set -euo pipefail

ENV_FILE=/etc/lemmy-backup.env
# shellcheck source=/dev/null
source "$ENV_FILE"
export RESTIC_REPOSITORY RESTIC_PASSWORD

PODMAN_USER="${PODMAN_USER:-salutok}"
PODMAN_UID="$(id -u "$PODMAN_USER")"
PODMAN_HOME="$(getent passwd "$PODMAN_USER" | cut -d: -f6)"
DUMP_DIR=/var/backups/lemmy
PICTRS_DATA="$PODMAN_HOME/.local/share/containers/storage/volumes/pictrs-data/_data"

mkdir -p "$DUMP_DIR"
chmod 700 "$DUMP_DIR"

echo "[1/3] pg_dump"
runuser -u "$PODMAN_USER" -- env XDG_RUNTIME_DIR="/run/user/$PODMAN_UID" \
    podman exec postgres pg_dump -U lemmy -d lemmy \
    | gzip > "$DUMP_DIR/lemmy-$(date +%F).sql.gz"
# локально держим только 3 последних дампа
find "$DUMP_DIR" -name 'lemmy-*.sql.gz' -type f | sort | head -n -3 | xargs -r rm --

echo "[2/3] restic backup"
restic cat config >/dev/null 2>&1 || restic init
restic backup \
    --tag lemmy \
    "$DUMP_DIR" \
    "$PICTRS_DATA" \
    "$PODMAN_HOME/lemmy"

echo "[3/3] restic forget/prune"
restic forget \
    --tag lemmy \
    --keep-daily "${KEEP_DAILY:-7}" \
    --keep-weekly "${KEEP_WEEKLY:-4}" \
    --keep-monthly "${KEEP_MONTHLY:-6}" \
    --prune

echo "OK: backup finished $(date -Is)"
