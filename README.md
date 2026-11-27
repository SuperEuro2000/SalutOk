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

## Security

Never commit plaintext secrets, private keys, credentials, or production
environment files.

Use Ansible Vault for encrypted production secrets.
