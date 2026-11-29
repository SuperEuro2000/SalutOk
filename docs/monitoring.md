# Мониторинг

Три независимых уровня. Первый уже работает, для двух других нужны бесплатные
аккаунты (5 минут в браузере).

## 1. Сервер: диск, сертификат, журнал — ✅ настроено

systemd-таймер `salutok-disk-check.timer` на сервере, ежедневно в 09:00 (±10 мин):

| Что проверяется | Порог | Действие |
|---|---|---|
| Диск `/` | 80 % — предупреждение, 90 % — критично | письмо на `alert_email` |
| TLS-сертификат `lemmy.salutok.ru` | истекает < 14 дней или TLS не отвечает | письмо |
| Размер journald | справочно, выводится в лог | — |

Защита от спама: не более одного письма на уровень в сутки (состояние в
`/var/lib/salutok/disk-alert.last`).

```bash
# запустить проверку вручную
ssh admin@155.212.222.243 'sudo /usr/local/bin/salutok-disk-check.sh'

# проверить канал алертов
ssh admin@155.212.222.243 'sudo /usr/local/bin/salutok-alert.sh "Тест" "Проверка"'

# статус таймера
ssh admin@155.212.222.243 'systemctl list-timers salutok-disk-check.timer'
```

Настройки — в `ansible/group_vars/lemmy/vars.yml` (`alert_email`, `disk_warn_pct`,
`disk_crit_pct`), деплой — `ansible-playbook playbooks/monitoring.yml`.

## 2. Внешний uptime — нужен аккаунт

Локальная проверка не заметит полного отказа сервера, поэтому нужен внешний чек.

**UptimeRobot** (бесплатно, 50 мониторов, интервал 5 мин):

1. Регистрация: https://uptimerobot.com → Sign Up (e-mail + пароль, без карты).
2. «+ Add New Monitor»:
   - Monitor Type: **HTTP(s)**
   - Friendly Name: `Lemmy SalutOk`
   - URL: `https://lemmy.salutok.ru/api/v3/site`
   - Monitoring Interval: **5 minutes**
   - Alert Contacts: ваш e-mail (подтвердить в письме)
3. Сохранить. Через 5–10 минут в дашборде будет статус **Up**.

Дополнительно можно добавить второй монитор на `https://lemmy.salutok.ru/`
(проверка фронтенда и TLS).

Альтернативы: HetrixTools, BetterStack Uptime (аналогично, бесплатные тарифы).

## 3. Бэкапы «не молчат» — UptimeRobot Heartbeat

Dead-man: если ночной бэкап не прошёл — приходит тревога. Используем UptimeRobot,
чтобы не заводить второй сервис (healthchecks.io тоже поддерживается).

**Настройка (2 минуты):**

1. В UptimeRobot: **+ Add New Monitor** → Monitor Type: **Heartbeat**
   - Friendly Name: `SalutOk backup`
   - Heartbeat Interval: **1 day** (или ближайший доступный вариант)
   - Alert contacts: ваш e-mail
2. Скопируйте **Heartbeat URL** вида
   `https://heartbeat.uptimerobot.com/m123456789-abcdef123`
3. На Mac сохраните его:

```bash
printf '%s' 'https://heartbeat.uptimerobot.com/ВАШ-URL' > ~/.config/salutok/healthcheck.url
chmod 600 ~/.config/salutok/healthcheck.url
```

Скрипт [pc-backup.sh](../scripts/pc-backup.sh) читает файл при каждом запуске:
в начале и после успешного бэкапа отправляет пинг. При падении скрипта для
healthchecks.io дополнительно шлётся `/fail`; для UptimeRobot достаточно
отсутствия пинга (интервал + grace).

**Проверка сразу:**

```bash
launchctl kickstart -k gui/$(id -u)/ru.salutok.backup
```

В дашборде UptimeRobot монитор должен стать **Up** в течение минуты.

**Альтернатива — healthchecks.io:** формат `https://hc-ping.com/<uuid>`,
скрипт автоматически распознаёт его и использует `/start` и `/fail`.

## Что делать при алерте

| Алерт | Первые шаги |
|---|---|
| Диск > 80 % | `du -sh /home/salutok/.local/share/containers/storage/volumes/pictrs-data`, при необходимости — очистка кэша миниатюр federation |
| Сертификат | `journalctl -u user@1000.service \| grep -i acme`, проверить DNS и `caddy` |
| Uptime «Down» | `ssh admin@155.212.222.243`, `podman ps`, `journalctl -u user@1000.service -n 100` |
| Бэкап не пришёл | проверить Mac включён, `~/Library/Logs/salutok-backup.log`, `restic snapshots` |
