#!/usr/bin/env bash
# Установка/обновление бэкапов Lemmy на macOS.
# Копирует скрипты в ~/Library/Application Support/salutok/bin (launchd не имеет
# доступа к ~/Documents из-за TCC), ставит launchd-агент на 04:30 и делает
# проверочный запуск.
#
#   ./pc-install.sh            # установить/обновить
#   ./pc-install.sh --no-run   # без немедленного запуска бэкапа
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/Library/Application Support/salutok/bin"
AGENT="$HOME/Library/LaunchAgents/ru.salutok.backup.plist"
LOG="$HOME/Library/Logs/salutok-backup.log"
LABEL="ru.salutok.backup"

echo ">>> проверка зависимостей"
command -v restic >/dev/null || { echo "нет restic: brew install restic"; exit 1; }
command -v rsync  >/dev/null || { echo "нет rsync"; exit 1; }
[ -r "$HOME/.config/salutok/restic.pass" ] || {
  echo "ОШИБКА: нет ~/.config/salutok/restic.pass"; exit 1; }

echo ">>> копирую скрипты в $DEST"
mkdir -p "$DEST" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
install -m 0755 "$SRC/pc-backup.sh" "$SRC/pc-restore.sh" "$DEST/"

echo ">>> рендерю launchd-агент"
sed -e "s|@SCRIPT@|$DEST/pc-backup.sh|" \
    -e "s|@LOG@|$LOG|" \
    "$SRC/ru.salutok.backup.plist" > "$AGENT"
plutil -lint "$AGENT" >/dev/null

echo ">>> перезагружаю агент"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENT"

if [ "${1:-}" != "--no-run" ]; then
  echo ">>> тестовый запуск"
  launchctl kickstart -k "gui/$(id -u)/$LABEL"
  sleep 5
  echo "--- лог ($LOG):"
  tail -n 20 "$LOG" || true
fi

echo "OK. Расписание: ежедневно 04:30. Ручной запуск:"
echo "  launchctl kickstart -k gui/\$(id -u)/$LABEL"
