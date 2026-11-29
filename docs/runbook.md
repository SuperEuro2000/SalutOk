# Runbook — эксплуатация SalutOk / Lemmy

Состояние на 2026-11-29.

## 1. Что развёрнуто

| Что | Где |
|-----|-----|
| VPS | Debian 13 (trixie), 2 vCPU, 4 GB RAM, 40 GB, IPv4 `155.212.222.243` |
| SSH | `admin@155.212.222.243` (ключ `~/.ssh/id_ed25519`), root закрыт, пароли отключены |
| Сервисы | rootless Podman (`salutok`), Quadlet-юниты в `/home/salutok/.config/containers/systemd/` |
| Конфиги | `/etc/lemmy/lemmy.hjson`, `/etc/lemmy/Caddyfile` |
| Секреты (локально) | `ansible/group_vars/lemmy/vault.yml` (vault), пароль — `.secrets/vault-pass` |
| Стек | postgres, pictrs, lemmy, lemmy-ui, caddy |
| NetBird | сервер `100.121.36.236`, Mac `100.121.39.25`; P2P не встаёт → релей |
| Сайт | имя `SalutOk`, админ `mars`, регистрация по заявке, федерация включена |

## 2. Доступ и управление

```bash
# основной путь — публичный адрес
ssh admin@155.212.222.243

# резервный путь — через overlay NetBird
ssh admin@100.121.36.236
```

По NetBird соединение идёт через релей (P2P не устанавливается — двойной NAT),
латентность ~100–1000 мс. Для администрирования приемлемо.

> ⚠️ macOS: при включении/отключении любого VPN (AmneziaVPN/VLESS, Tailscale)
> демон NetBird кэширует интерфейс и падает с
> `set IP_BOUND_IF: device not configured (interface: utunXX)`. Лечится:
> `sudo netbird service restart` либо `netbird down && netbird up --disable-dns`.
> Управление DNS (`--disable-dns`) обязательно: иначе NetBird подменяет системный
> резолвер на `100.121.255.254` внутри туннеля и ломает разрешение имён в системе.

Полезные алиасы (добавить локально):

```bash
alias lemmy-ps='ssh admin@155.212.222.243 "sudo runuser -u salutok -- env XDG_RUNTIME_DIR=/run/user/\$(id -u salutok) podman ps"'
alias lemmy-logs='ssh admin@155.212.222.243 "sudo journalctl --user-unit lemmy -f"'
```

Логи контейнера: `podman logs -f lemmy` (под `salutok`).

## 3. Деплой и изменения

Ansible запускается с этой машины из `ansible/` (venv уже создан):

```bash
cd ansible
./pb playbooks/bootstrap.yml   # ОС, SSH, firewall
./pb playbooks/netbird.yml     # после получения Setup Key
./pb playbooks/lemmy.yml       # стек Lemmy
./pb playbooks/monitoring.yml  # алерты: диск, сертификат, почта
./pb playbooks/backup.yml      # restic-таймер (альтернатива)
```

Vault-пароль передаётся переменной окружения (в `ansible.cfg` он не прописан,
чтобы репозиторий работал в CI и после клонирования):

```bash
export ANSIBLE_VAULT_PASSWORD_FILE=../.secrets/vault-pass
# либо короче — обёртка, она добавит и путь к venv:
./pb playbooks/lemmy.yml
```

## 4. Обновление Lemmy

1. Прочитать [release notes](https://github.com/LemmyNet/lemmy/releases) (миграции БД!).
2. Бэкап: `ssh admin@... 'sudo systemctl start lemmy-backup.service'`.
3. Изменить `lemmy_image` и `lemmy_ui_image` в `ansible/group_vars/lemmy/vars.yml`.
4. `ansible-playbook playbooks/lemmy.yml`.
5. Smoke-тест: `scripts/health-check.sh lemmy.salutok.ru <логин>`.

## 5. Бэкапы

Настроены на домашнем Mac (pull-модель, ежедневно 04:30) — подробности в
[backup.md](backup.md). Быстрые команды:

```bash
launchctl kickstart -k gui/$(id -u)/ru.salutok.backup   # запустить сейчас
tail -f ~/Library/Logs/salutok-backup.log
restic -r ~/Backups/salutok snapshots
```

### Альтернатива (не используется): push с сервера

Скрипт: `/usr/local/bin/lemmy-backup.sh`, таймер `lemmy-backup.timer` (04:30, хранение 7/4/6).
Ручной запуск и проверка:

```bash
sudo systemctl start lemmy-backup.service
sudo journalctl -u lemmy-backup -n 40 --no-pager
sudo restic snapshots   # с /etc/lemmy-backup.env
```

Восстановление: `/usr/local/bin/lemmy-restore.sh latest` (останавливает стек, восстанавливает БД и медиа).

## 6. Известные грабли (проверено на практике)

| Симптом | Причина | Решение |
|---------|---------|---------|
| `PasswordAuthentication yes` не отключается | cloud-init кладёт `50-cloud-init.conf`, sshd берёт **первое** значение | наш файл — `10-hardening.conf` |
| `lemmy` падает с `Permission denied (os error 13)` на конфиге | внутри образа процесс работает как `lemmy`, а конфиг в `0700`-каталоге `/home/salutok` | конфиги в `/etc/lemmy` с `0644` |
| Caddy: `NXDOMAIN looking up A for lemmy...` | нет A-записи | добавить A → `155.212.222.243` |
| `group_vars` не применяются | Ansible ищет их рядом с плейбуком/инвенторём | симлинк `ansible/playbooks/group_vars → ../group_vars` |
| `cannot chdir to /home/admin` при `runuser` | сохранён cwd | `sh -c "cd / && ..."` |

## 6a. Почта (SMTP)

Отправка через Beget: `smtp.beget.com:465` (SSL), ящик `mail@salutok.ru`.
Креды — в vault (`vault_smtp_*`), в конфиге — блок `email` в `/etc/lemmy/lemmy.hjson`.
Включается флагом `lemmy_smtp_enabled: true` в `group_vars/lemmy/vars.yml`.

⚠️ Beget разрешает отправку только если **MX домена указывают на Beget**
(`mx1/mx2.beget.com`). Иначе ответ `550: You can send from only domains with BeGet MX records`.

DNS (зона на NS Timeweb):

| Тип | Имя | Значение |
|---|---|---|
| MX | `@` | `10 mx1.beget.com`, `10 mx2.beget.com` |
| TXT | `@` | `v=spf1 redirect=beget.com` |
| TXT | `_dmarc` | `v=DMARC1; p=none; rua=mailto:mail@salutok.ru` |
| TXT | `<селектор>._domainkey` | DKIM — если Beget выдаст ключ (сейчас подписывает сам) |

Проверка отправки:

```bash
curl -sS -X POST https://lemmy.salutok.ru/api/v3/user/password_reset \
  -H 'Content-Type: application/json' -d '{"email":"ВАШ@АДРЕС"}'
# ожидаем {"success":true}; при ошибке — подсказка в логах контейнера lemmy
```

## 7. Ротация секретов

Секреты в `ansible/group_vars/lemmy/vault.yml` (AES256, пароль — `.secrets/vault-pass`).

**Пароль БД / ключ pict-rs:**

```bash
cd ansible
# 1) новый секрет
NEW_DB=$(openssl rand -hex 24); NEW_PIC=$(openssl rand -hex 32)
# 2) расшифровать → заменить → зашифровать (см. историю команд / скрипт)
# 3) сменить пароль в самой БД:
printf "ALTER USER lemmy WITH PASSWORD '%s';\n" "$NEW_DB" | \
  ssh admin@155.212.222.243 "sudo runuser -u salutok -- env XDG_RUNTIME_DIR=/run/user/\$(id -u salutok) \
  sh -c 'cd / && podman exec -i postgres psql -U lemmy -d postgres'"
# 4) применить:
ansible-playbook playbooks/lemmy.yml
```

**NetBird Setup Key** — отозвать в консоли (Setup Keys → Delete), выпустить новый,
обновить `vault_netbird_setup_key`. Уже подключённые пиры ключ не используют.

**Правила:** вывод `lemmy.hjson` в логи/чат не печатать (в нём пароль БД).
WireGuard-ключи в `netbird status` — публичные, не секреты.

## 8. Следующие шаги

- [x] A-запись `lemmy.salutok.ru` → `155.212.222.243` (TTL 600), TLS Let's Encrypt до 2027-02-26
- [x] Регистрация админа `mars`, имя сайта `SalutOk`
- [x] Федерация проверена: 44 инстанса, 154 поста, 149 комментариев
- [x] NetBird подключён (сервер + Mac)
- [ ] Публичный SSH пока **не закрываем**: macOS-клиент теряет туннель при смене VPN
- [x] Бэкапы на домашний Mac: restic + launchd 04:30, проверено (снапшоты + restore)
- [x] SMTP через Beget (MX/SPF/DMARC настроены, отправка работает)
- [ ] Локальное сообщество (сейчас 0 своих сообществ — контент только из федерации)
- [x] Мониторинг диска/сертификата — systemd-таймер + e-mail алерты (09:00)
- [ ] Внешний uptime (UptimeRobot) и dead-man бэкапов (healthchecks.io) — см. [monitoring.md](monitoring.md)
