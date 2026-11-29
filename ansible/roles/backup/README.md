# Роль backup — альтернатива (push-модель)

> ⚠️ **Основной способ сейчас — pull-модель**: ПК сам забирает бэкап.
> См. [docs/backup.md](../../../docs/backup.md) и `scripts/pc-backup.sh`.
> Эта роль (restic на сервере → sftp на ПК) не используется и оставлена на случай,
> если дома появится Linux-машина с sshd.

# Подготовка домашнего ПК (push-модель)

Бэкапы уходят по sftp на домашний ПК через NetBird. Один раз настроить ПК:

1. Установить NetBird и залогинить ПК в ту же сеть (peer `home-pc`).
2. Создать пользователя и каталог репозитория:

   ```bash
   sudo useradd -m -s /bin/sh restic
   sudo mkdir -p /srv/restic/salutok
   sudo chown restic:restic /srv/restic/salutok
   ```

3. На VPS сгенерировать ключ root'а и скопировать на ПК:

   ```bash
   sudo ssh-keygen -t ed25519 -f /root/.ssh/id_ed25519 -N ''
   sudo cat /root/.ssh/id_ed25519.pub  # добавить в ~restic/.ssh/authorized_keys на ПК
   sudo ssh restic@<netbird-ip-пк> true   # принять host key
   ```

4. В NetBird ACL разрешить vps → home-pc: 22/tcp.
5. Указать NetBird-IP ПК в `restic_repository` (group_vars/lemmy/vars.yml),
   пароль репозитория — в vault (`vault_restic_password`).
6. Прогнать `ansible-playbook playbooks/backup.yml`, затем вручную проверить:

   ```bash
   sudo systemctl start lemmy-backup.service && sudo journalctl -u lemmy-backup -f
   ```

⚠️ Пароль restic храните также вне сервера (менеджер паролей): без него бэкапы нечитаемы.
Раз в месяц — тестовое восстановление (`lemmy-restore.sh latest` на тестовой VM).
