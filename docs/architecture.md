# SalutOk — целевая архитектура (Lemmy)

Статус: черновик v1 · Дата: 2026-11-28

## 1. Цель

Развернуть федеративную соцсеть [Lemmy](https://github.com/LemmyNet/lemmy) на одном
VPS под доменом `salutok.ru` (поддомен), с управлением через Ansible, контейнерами
на Podman (Quadlet/systemd) и административным доступом через NetBird.

## 2. Ключевые решения (ADR-кратко)

| # | Решение | Выбор | Обоснование |
|---|---------|-------|-------------|
| D1 | Поддомен Lemmy | ✅ `lemmy.salutok.ru` | Имя инстанса в федерации **нельзя сменить** после запуска. Apex `salutok.ru` оставляем под лендинг/другие сервисы. |
| D2 | Контейнеры | Podman 5.x + Quadlet, rootless | Без root-демона, нативная интеграция с systemd (автозапуск, зависимости, журнал), `podman auto-update`, меньше поверхность атаки, чем у Docker. |
| D3 | Reverse proxy | **Caddy** (edge + маршрутизация Lemmy) | Lemmy требует выбора upstream по заголовку `Accept` (ActivityPub → backend, HTML → UI). Caddy делает это нативно (header matcher) + авто-TLS (Let's Encrypt) + простой конфиг. Pingap матчит только host/path — для Lemmy ему нужен был бы ещё внутренний nginx; выигрыш pingora-производительности на малом инстансе нулевой. Pingap — кандидат на будущий multi-service edge, не для MVP. |
| D4 | Админ-доступ | NetBird Cloud (overlay-сеть) | SSH и внутренние сервисы доступны только по NetBird-адресам (100.x); публично открыты лишь 80/443. Домашний ПК в той же overlay-сети — адекватный сценарий (админка, бэкапы). Публичный трафик Lemmy через NetBird **не** идёт. |
| D5 | Версия Lemmy | Стабильная 0.19.x, пин по тегу | 1.0 на подходе; пиним конкретный тег, обновления — вручную (миграции БД), без `latest`. |
| D6 | Почта | ✅ Отложено (запуск без SMTP) | Добавляется в любой момент: блок `email` в `lemmy.hjson` + передеплой. До этого email-верификация выключена, сброс пароля недоступен. Релей выберем позже (SMTP хостера, Yandex 360 и т.п.). |
| D7 | Бэкапы | ✅ restic на домашнем Mac, pull-модель | ПК сам забирает pg_dump + том pict-rs + `/etc/lemmy` по SSH и кладёт в локальный шифрованный репозиторий. Сервер не имеет доступа к ПК — компрометация сервера не угрожает домашней сети. |

## 3. Схема

```
Интернет (пользователи + федерация)
        │  A/AAAA: lemmy.salutok.ru
        ▼
┌─────────────────────────── VPS (Debian 13, 2 vCPU / 4 GB / 40 GB) ──────────────┐
│  nftables: открыто только 80/443 (+ NetBird исходящий)                          │
│                                                                                 │
│  ┌─ Caddy :80/:443 ── TLS (Let's Encrypt), HTTP→HTTPS ─────────────┐            │
│  │   Accept: application/activity+json | /api | /pictrs | /feeds   │            │
│  │   /nodeinfo | /.well-known  ──────────────► lemmy (backend)     │            │
│  │   остальное (HTML) ───────────────────────► lemmy-ui            │            │
│  └──────────────────────────────────────────────────────────────── ┘            │
│                                                                                 │
│  Podman (rootless, Quadlet/systemd), внутренняя сеть "lemmy":                   │
│   ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌───────────────┐                   │
│   │  lemmy   │──│ postgres │  │ pict-rs  │  │   lemmy-ui    │                   │
│   │ backend  │  │  16/17   │  │ (медиа)  │  │  (frontend)   │                   │
│   └────┬─────┘  └────┬─────┘  └────┬─────┘  └───────────────┘                   │
│        │ SMTP       volume        volume                                        │
│        ▼                                                                        │
│  внешний SMTP-релей (D6)                                                        │
│                                                                                 │
│  NetBird agent (100.x) ◄── SSH/админка/метрики/бэкапы ──► домашний ПК (100.x)   │
└─────────────────────────────────────────────────────────────────────────────────┘
```

## 4. Компоненты

| Компонент | Образ (пример) | Назначение | ~RAM |
|-----------|----------------|-----------|------|
| caddy | `docker.io/library/caddy:2` | TLS, vhosts, маршрутизация по Accept/path | 50 MB |
| lemmy | `docker.io/dessalines/lemmy:0.19.x` | Backend, API, федерация | 300 MB |
| lemmy-ui | `docker.io/dessalines/lemmy-ui:0.19.x` | Web-фронтенд (SSR) | 250 MB |
| pict-rs | `docker.io/asonix/pictrs:0.5` | Хранилище изображений | 200 MB |
| postgres | `docker.io/postgres:16-alpine` | БД (`shared_buffers≈512MB`) | 800 MB–1 GB |

Итого ≈ 1.6–1.9 GB под нагрузкой → **4 GB RAM достаточно** с запасом (2 GB — впритык, не стоит).
Диск: система+образы ~8 GB, БД малого инстанса — единицы GB; растёт в основном
pict-rs (медиа, в т.ч. кэш федерации) → 40 GB хватит на старт, мониторить; pict-rs
умеет object storage, если упрёмся.

IPv4 обязателен (федерация); IPv6 включаем, если тариф отдаёт — AAAA-запись плюсом.

## 5. Сеть и безопасность

- **nftables**:入 80/tcp, 443/tcp — всем; 22/tcp — только с NetBird-интерфейса
  (на время бутстрапа 22 открыт публично, закрывается в фазе 2).
- **NetBird Cloud**: peer «vps-salutok» + peer «home-pc»; ACL в консоли NetBird —
  доступ home→vps по 22/tcp и сервисным портам. Агент ходит наружу сам (UDP/443),
  входящих портов не требует.
- SSH: только ключи, `PasswordAuthentication no`, fail2ban/sshguard.
- Rootless Podman: сервис-пользователь `salutok` + `loginctl enable-linger`;
  `net.ipv4.ip_unprivileged_port_start=80`, чтобы rootless Caddy слушал 80/443.
- Секреты: только Ansible Vault (`ansible/group_vars/lemmy/vault.yml`), в репо —
  шаблоны `*.example`.
- Обновления ОС: unattended-upgrades (security). Образы: пин тегов, `podman auto-update`
  только для некритичных (caddy); lemmy/postgres — вручную по релиз-нотам.

## 6. Раскладка в репозитории (целевая)

```
ansible/
  inventory/production/hosts.yml        # vps: публичный IP → потом NetBird IP
  group_vars/lemmy/{vars.yml, vault.yml}
  playbooks/{bootstrap.yml, netbird.yml, lemmy.yml, backup.yml, site.yml}
  roles/{base, netbird, podman, caddy, lemmy, backup}/
services/lemmy/
  config/lemmy.hjson.j2                 # шаблон конфига Lemmy
  config/Caddyfile.j2
  quadlet/*.{container,network,volume}  # lemmy, lemmy-ui, pictrs, postgres, caddy
scripts/
  backup.sh  restore.sh  health-check.sh
docs/
  architecture.md  implementation-plan.md  runbook.md (позже)
.github/workflows/lint.yml              # ansible-lint, yamllint
```

## 7. Эксплуатация

- **Бэкапы**: ночной `pg_dump` + снапшот томов pict-rs → restic-репозиторий
  (домашний ПК через NetBird и/или S3-совместимое хранилище). Ежемесячный тестовый restore.
- **Мониторинг (фаза 2)**: node_exporter/cadvisor за NetBird + внешний uptime-чек
  (healthcheck `/api/v3/site`).
- **Логи**: journald (Quadlet пишет туда автоматически), ротация по умолчанию.
- **Обновление Lemmy**: прочитать release notes → бэкап → поднять тег в vars →
  `ansible-playbook lemmy.yml` → smoke-тест федерации.

## 8. Открытые вопросы

1. (D6) Выбор SMTP-релея — отложено, не блокирует запуск.
2. Тариф VPS: подтвердить 2 vCPU / 4 GB / 40 GB (достаточно) и наличие IPv6.
3. Точный тег lemmy-ui на момент деплоя (сверить с release notes Lemmy).
