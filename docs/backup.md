# Бэкапы Lemmy на домашний ПК (macOS)

Модель — **pull**: ПК сам забирает данные с сервера. Сервер не имеет доступа к ПК,
поэтому компрометация сервера не даёт доступа к вашей машине и другим её данным.

## Что уже настроено

| Компонент | Где |
|---|---|
| restic 0.20 | `/opt/homebrew/bin/restic` (Homebrew) |
| Репозиторий | `~/Backups/salutok` (шифрованный, дедуплицированный) |
| Рабочий каталог | `~/Backups/work` (дамп БД, медиа, конфиги) |
| Пароль репозитория | `~/.config/salutok/restic.pass` (0600) — **тот же** в vault (`vault_restic_password`) |
| Скрипт бэкапа | `~/Library/Application Support/salutok/bin/pc-backup.sh` |
| Скрипт восстановления | `~/Library/Application Support/salutok/bin/pc-restore.sh` |
| Расписание | launchd `ru.salutok.backup`, ежедневно **04:30** |
| Лог | `~/Library/Logs/salutok-backup.log` |

Исходники скриптов — в репозитории ([pc-backup.sh](../scripts/pc-backup.sh),
[pc-restore.sh](../scripts/pc-restore.sh)); в `Application Support` лежит копия,
т.к. launchd не имеет доступа к `~/Documents` (защита TCC).

## Что попадает в снапшот

1. `pg_dump` всей БД Lemmy (gzip);
2. том pict-rs (медиа, включая аватары и картинки федерации);
3. `/etc/lemmy` (Caddyfile + lemmy.hjson с секретами — репозиторий шифруется).

Хранение: **7 дневных / 4 недельных / 6 месячных** снапшотов, лишнее удаляется
автоматически (`restic forget --prune`).

## Ежедневная эксплуатация

```bash
# посмотреть снапшоты и их размер
restic -r ~/Backups/salutok snapshots

# место на диске
du -sh ~/Backups/salutok

# запустить бэкап вручную (не дожидаясь расписания)
launchctl kickstart -k gui/$(id -u)/ru.salutok.backup
tail -f ~/Library/Logs/salutok-backup.log

# статус агента
launchctl print gui/$(id -u)/ru.salutok.backup | head -15
```

Если Mac спал в 04:30 — задача выполнится при пробуждении. Если Mac выключен
несколько дней — снапшоты за эти дни не появятся (пропуск, не ошибка).

## Проверка и восстановление

```bash
# 1) Безопасная проверка: развернуть снапшот локально, ничего не меняя на сервере
~/Library/Application\ Support/salutok/bin/pc-restore.sh latest

# 2) Убедиться, что дамп валиден
gunzip -c ~/Backups/restore/.../lemmy-YYYY-MM-DD.sql.gz | grep -c "CREATE TABLE"

# 3) Применить на сервере (ПЕРЕЗАПИШЕТ текущие БД и медиа!)
~/Library/Application\ Support/salutok/bin/pc-restore.sh latest --apply

# 4) Целостность репозитория (раз в месяц)
restic -r ~/Backups/salutok check --read-data-subset=10%
```

Проверку в режиме `--apply` стоит делать на тестовой машине, а не на проде.
Еженедельно скрипт сам проверяет 10 % данных (`restic check`) по воскресеньям.

## Если сменится адрес сервера

```bash
# через публичный IP (по умолчанию)
SALUTOK_SERVER=admin@155.212.222.243 \
  ~/Library/Application\ Support/salutok/bin/pc-backup.sh

# через NetBird (если публичный SSH будет закрыт)
SALUTOK_SERVER=admin@100.121.36.236 \
  ~/Library/Application\ Support/salutok/bin/pc-backup.sh
```

Чтобы изменить навсегда — правьте `SERVER=` в `pc-backup.sh` (и перекопируйте в
`Application Support`), либо задайте `SALUTOK_SERVER` в launchd (`EnvironmentVariables`).

## Чего в бэкапе НЕТ

- Сама ОС и контейнерные образы — восстанавливаются прогоном Ansible
  (`playbooks/site.yml`) на новом VPS.
- Логи и метрики.

То есть полное восстановление = новый VPS → Ansible → `pc-restore.sh --apply`.

## Безопасность

- Пароль репозитория хранится в двух местах: `~/.config/salutok/restic.pass` и
  Ansible Vault. **Без него бэкапы нерасшифровываемы** — продублируйте в менеджер паролей.
- Репозиторий шифруется на клиенте: на диске ПК лежит только шифротекст.
- Скрипт использует SSH-ключ пользователя к серверу (только чтение данных через `sudo -n runuser`).
