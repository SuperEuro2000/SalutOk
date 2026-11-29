#!/usr/bin/env bash
# Восстановление Lemmy из бэкапа, лежащего на домашнем ПК.
# Запускается НА ПК. По умолчанию НИЧЕГО не меняет на сервере — только
# разворачивает снапшот в указанный каталог для проверки.
#
#   ./pc-restore.sh latest              # проверить снапшот (безопасно)
#   ./pc-restore.sh latest --apply      # залить на сервер (ОПАСНО, перезапишет БД и медиа)
set -euo pipefail

SNAPSHOT="${1:-latest}"
MODE="${2:-check}"
SERVER="${SALUTOK_SERVER:-admin@155.212.222.243}"
REPO="${SALUTOK_REPO:-$HOME/Backups/salutok}"
PASS_FILE="${RESTIC_PASSWORD_FILE:-$HOME/.config/salutok/restic.pass}"
RESTORE_DIR="${SALUTOK_RESTORE_DIR:-$HOME/Backups/restore}"

export RESTIC_REPOSITORY="$REPO"
export RESTIC_PASSWORD_FILE="$PASS_FILE"

echo ">>> Восстанавливаю снапшот '$SNAPSHOT' в $RESTORE_DIR"
rm -rf "$RESTORE_DIR"
restic restore "$SNAPSHOT" --target "$RESTORE_DIR"

DUMP="$(find "$RESTORE_DIR" -name 'lemmy-*.sql.gz' | sort | tail -n1)"
PICTRS="$(find "$RESTORE_DIR" -type d -name pictrs | head -n1)"
[ -n "$DUMP" ] && echo "дамп БД:  $DUMP ($(du -h "$DUMP" | cut -f1))"
[ -n "$PICTRS" ] && echo "медиа:    $PICTRS ($(du -sh "$PICTRS" | cut -f1))"
echo "конфиги:  $(find "$RESTORE_DIR" -type d -name lemmy -path "*/config/*" | head -n1)"

if [ "$MODE" != "--apply" ]; then
  cat <<EOF

Восстановление развёрнуто локально. Проверить содержимое:
  gunzip -c "$DUMP" | head -30

Применить на сервере (перезапишет текущую БД и медиа!):
  $0 $SNAPSHOT --apply
EOF
  exit 0
fi

echo ">>> ВНИМАНИЕ: восстанавливаю на $SERVER"
read -r -p "Продолжить? Введите yes: " ans
[ "$ans" = "yes" ] || { echo "Отменено"; exit 1; }

echo ">>> заливаю дамп БД"
gunzip -c "$DUMP" | ssh -o BatchMode=yes "$SERVER" \
  'sudo -n runuser -u salutok -- env XDG_RUNTIME_DIR=/run/user/$(id -u salutok) \
     sh -c "cd / && podman exec -i postgres psql -U lemmy -d lemmy"'

echo ">>> заливаю медиа"
rsync -a --delete --rsync-path="sudo rsync" -e 'ssh -o BatchMode=yes' \
  "$PICTRS/" "$SERVER:/home/salutok/.local/share/containers/storage/volumes/pictrs-data/_data/"
ssh -o BatchMode=yes "$SERVER" \
  'sudo chown -R salutok:salutok /home/salutok/.local/share/containers/storage/volumes/pictrs-data/_data'

echo ">>> перезапускаю стек"
ssh -o BatchMode=yes "$SERVER" \
  'sudo -n runuser -u salutok -- env XDG_RUNTIME_DIR=/run/user/$(id -u salutok) \
     sh -c "cd / && systemctl --user restart pictrs lemmy lemmy-ui caddy"'

echo "OK: восстановление выполнено. Проверьте https://lemmy.salutok.ru"
