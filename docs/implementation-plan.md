# SalutOk — план реализации

Основа: [architecture.md](./architecture.md). Каждая фаза заканчивается проверяемым
результатом; коммитим по фазам.

## Фаза 0 — Решения и подготовка (до аренды сервера)

- [x] Зафиксировать поддомен Lemmy: **`lemmy.salutok.ru`** — необратимо для федерации
- [x] SMTP: отложен (D6) — запускаемся без почты, email-верификация выключена; добавим релей позже
- [x] Бэкапы: restic → домашний ПК через NetBird (D7)
- [x] Арендован VPS: Debian 13, 2 vCPU / 4 GB / 40 GB, IPv4 `155.212.222.243`
- [x] DNS: `A` `lemmy.salutok.ru` → `155.212.222.243` (TTL 600)
- [ ] Завести NetBird Cloud аккаунт, поставить агент на домашний ПК

Результат: домен резолвится в IP сервера, решения записаны в architecture.md.

## Фаза 1 — Каркас Ansible и бутстрап сервера

- [x] `ansible/inventory/production/hosts.yml`, `ansible.cfg`, `requirements.yml` (коллекции: `containers.podman`, `ansible.posix`)
- [x] Роль `base`: админ-пользователь + SSH-ключи, sshd-hardening (ключи only), nftables (22/80/443), unattended-upgrades, fail2ban, timezone/NTP, sysctl (`ip_unprivileged_port_start=80`)
- [x] `ansible/group_vars/lemmy/vault.yml.example` — шаблон секретов (реальный vault.yml создаётся при деплое: `cp` → заполнить → `ansible-vault encrypt`)
- [x] CI: `.github/workflows/lint.yml` — yamllint + ansible-lint + shellcheck (локально всё зелёное)
- [x] Прогон `bootstrap.yml` на сервере: admin-пользователь, SSH-hardening, nftables, fail2ban
  - попутно исправлено: `10-hardening.conf` (cloud-init перебивает 50-), симлинк `playbooks/group_vars`

Результат: `ansible-playbook playbooks/bootstrap.yml` идемпотентно настраивает чистый сервер; вход по ключу, пароли отключены.

## Фаза 2 — NetBird

- [ ] Роль `netbird`: установка агента, join по setup key
- [ ] ACL в консоли NetBird: home-pc → vps (22/tcp и сервисные порты)
- [ ] Проверить SSH по NetBird-IP (100.x) с домашнего ПК
- [ ] Закрыть 22/tcp в nftables для публичного интерфейса; инвентори Ansible переключить на NetBird-IP

Результат: публично открыты только 80/443; управление — только через overlay.
Откат: доступ через консоль/VNC хостера.

## Фаза 3 — Podman + Quadlet

- [x] Роль `podman`: пакеты, сервис-пользователь `salutok`, `loginctl enable-linger salutok`
- [ ] Quadlet-сеть `lemmy.network`; тома: `postgres-data`, `pictrs-data`, `caddy-data`
- [ ] `podman-auto-update.timer` (только для образов с явной меткой, см. D5)

Результат: ✅ стек поднимается автоматически после reboot (проверено).

## Фаза 4 — Стек Lemmy

За основу берём официальный [docker-compose Lemmy](https://github.com/LemmyNet/lemmy/blob/main/docker/docker-compose.yml) и [lemmy-ansible](https://github.com/LemmyNet/lemmy-ansible), переводя в Quadlet.

- [x] Quadlet-юниты: `postgres.container` → `pictrs.container` → `lemmy.container` → `lemmy-ui.container` → `caddy.container` (зависимости через `After=`/`Requires=`)
- [x] `services/lemmy/config/lemmy.hjson.j2` (конфиги разложены в `/etc/lemmy`, см. runbook — иначе контейнер не читает файл)
- [x] `Caddyfile.j2` для `lemmy.salutok.ru` (провалидирован `caddy adapt`): авто-TLS; matcher по `Accept: application/activity+json` и путям `/api`, `/pictrs`, `/feeds`, `/nodeinfo`, `/.well-known`, POST-запросы → lemmy; остальное → lemmy-ui
- [x] Роль `lemmy` + плейбук `lemmy.yml`: шаблоны конфигов → quadlet-файлы → `daemon-reload` → запуск
- [x] Первичная настройка: админ `mars`, сайт `SalutOk`, название инстанса, правила, закрытая/открытая регистрация (на старте — заявки + капча)

Результат: ✅ TLS-сертификат Let's Encrypt получен, `/setup` открывается, API/nodeinfo/Accept-роутинг проверены.

## Фаза 5 — Проверка федерации

- [x] `curl -H 'Accept: application/activity+json' https://lemmy.salutok.ru/u/mars` → валидный JSON (а не HTML)
- [x] `/.well-known/webfinger?resource=acct:...`, `/nodeinfo/2.1` отвечают
- [x] Подписка на `technology@lemmy.world` и др.: 44 инстанса, 154 поста, 149 комментариев — федерация двусторонняя
- [x] ActivityPub-объекты инстанса отдаются извне с `content-type: application/activity+json`

Результат: ✅ двусторонняя федерация работает. `docs/runbook.md` содержит чек-лист.

## Фаза 6 — Почта, бэкапы, обновления

- [x] SMTP: Beget (`smtp.beget.com:465`), отправка проверена; MX/SPF/DMARC настроены
- [x] Бэкапы: pull-модель — `scripts/pc-backup.sh` на Mac (pg_dump + медиа + `/etc/lemmy` → restic), launchd 04:30; проверено
- [x] `scripts/pc-restore.sh`: восстановление проверено (620 файлов, дамп валиден, 75 таблиц)
- [ ] `docs/runbook.md`: процедура обновления Lemmy (release notes → backup → bump тега → deploy → smoke-тест), восстановление, типовые инциденты

Результат: письма доходят; бэкап автоматический, restore проверен документированной процедурой.

## Фаза 7 — Эксплуатация и полировка (опционально)

- [x] Локальный мониторинг: диск, TLS, журнал → e-mail (systemd-таймер)
- [ ] Внешний uptime-мониторинг на `/api/v3/site` + алерт (нужен аккаунт)
- [ ] node_exporter/netdata за NetBird (без публичных портов)
- [x] Алерт на заполнение диска (pict-rs растёт от кэша федерации)
- [ ] Ревизия: план на pict-rs object storage при росте медиа; оценка pingap как общего edge, если сервисов станет несколько

## Порядок и ориентировочные трудозатраты

| Фаза | Зависит от | Оценка |
|------|-----------|--------|
| 0 | — | 1–2 ч (+ ожидание DNS/VPS) |
| 1 | 0 | 3–5 ч |
| 2 | 1 | 1–2 ч |
| 3 | 1 | 2–3 ч |
| 4 | 2, 3 | 4–6 ч |
| 5 | 4 | 1–2 ч |
| 6 | 4 | 3–4 ч |
| 7 | 5, 6 | по желанию |

Итого MVP (фазы 0–5): ~1.5–2 дня чистой работы.
