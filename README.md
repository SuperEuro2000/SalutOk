# SalutOk

Self-hosted infrastructure and automation for the SalutOk project.

## Services

- Lemmy — federated social network (ActivityPub)

## Infrastructure

- Ansible — deployment and configuration management
- PostgreSQL — database
- Rust — application and automation development

## Repository structure

- `ansible/` — infrastructure automation
- `services/` — service-specific configuration
- `scripts/` — operational scripts
- `docs/` — architecture and documentation
  - [Target architecture](docs/architecture.md)
  - [Implementation plan](docs/implementation-plan.md)
  - [Runbook](docs/runbook.md)
  - [Бэкапы на домашний ПК](docs/backup.md)
  - [Мониторинг](docs/monitoring.md)

## Security

Never commit plaintext secrets, private keys, credentials, or production
environment files.

Use Ansible Vault for encrypted production secrets.
