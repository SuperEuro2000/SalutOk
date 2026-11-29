#!/usr/bin/env bash
# Восстановление Lemmy из restic-бэкапа. ЗАПУСКАТЬ ВРУЧНУЮ и вдумчиво.
# Использование: ./restore.sh <snapshot-id|latest>
set -euo pipefail

SNAPSHOT="${1:?Usage: restore.sh <snapshot-id|latest>}"
ENV_FILE=/etc/lemmy-backup.env
# shellcheck source=/dev/null
source "$ENV_FILE"
export RESTIC_REPOSITORY RESTIC_PASSWORD

PODMAN_USER="${PODMAN_USER:-salutok}"
PODMAN_UID="$(id -u "$PODMAN_USER")"
PODMAN_HOME="$(getent passwd "$PODMAN_USER" | cut -d: -f6)"
RESTORE_DIR=/var/tmp/lemmy-restore
URUN=(runuser -u "$PODMAN_USER" -- env "XDG_RUNTIME_DIR=/run/user/$PODMAN_UID")

echo ">>> Восстанавливаю snapshot '$SNAPSHOT' в $RESTORE_DIR"
rm -rf "$RESTORE_DIR"
restic restore "$SNAPSHOT" --target "$RESTORE_DIR"

echo ">>> Останавливаю стек (кроме postgres)"
for s in caddy lemmy-ui lemmy pictrs; do
    "${URUN[@]}" systemctl --user stop "$s.service" || true
done

DUMP="$(find "$RESTORE_DIR" -name 'lemmy-*.sql.gz' | sort | tail -n1)"
echo ">>> Восстанавливаю БД из $DUMP"
"${URUN[@]}" podman exec postgres psql -U lemmy -d postgres \
    -c "DROP DATABASE IF EXISTS lemmy;" -c "CREATE DATABASE lemmy OWNER lemmy;"
gunzip -c "$DUMP" | "${URUN[@]}" podman exec -i postgres psql -U lemmy -d lemmy

echo ">>> Восстанавливаю том pict-rs"
PICTRS_DATA="$PODMAN_HOME/.local/share/containers/storage/volumes/pictrs-data/_data"
PICTRS_SRC="$(find "$RESTORE_DIR" -type d -path '*/pictrs-data/_data' | head -n1)"
rsync -a --delete "$PICTRS_SRC/" "$PICTRS_DATA/"
chown -R "$PODMAN_USER:$PODMAN_USER" "$PICTRS_DATA"

echo ">>> Запускаю стек"
for s in pictrs lemmy lemmy-ui caddy; do
    "${URUN[@]}" systemctl --user start "$s.service"
done

echo "OK: restore finished. Проверь сайт и scripts/health-check.sh"
