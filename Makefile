# Alfresco Content Services 26.2 Community - production stack
SHELL := /bin/bash
.DEFAULT_GOAL := help

.PHONY: help preflight secrets pull start start-observability stop status logs backup restore upgrade config validate

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2}'

preflight: ## Run host/environment preflight checks
	./scripts/01-preflight.sh

secrets: ## Generate .env secrets + metadata keystore + TLS cert
	./scripts/02-generate-secrets.sh

cert: ## (Re)generate the internal self-signed TLS certificate
	./scripts/10-generate-cert.sh

pull: ## Pull all pinned images
	./scripts/03-pull-images.sh

validate: ## Validate the compose file
	docker compose config -q && echo "compose OK"

start: ## Start the core stack
	./scripts/04-start.sh

start-observability: ## Start the stack including Kibana
	./scripts/04-start.sh --observability

stop: ## Stop the stack (keep data)
	./scripts/05-stop.sh

status: ## Show status
	./scripts/06-status.sh

logs: ## Follow repository logs
	docker compose logs -f alfresco

backup: ## Online backup
	./scripts/07-backup.sh

backup-offline: ## Offline backup (brief downtime)
	./scripts/07-backup.sh --offline

sync-backup: ## Copy backups to the external destination (BACKUP_REMOTE)
	./scripts/11-sync-backup.sh

upgrade: ## Backup, pull and recreate
	./scripts/09-upgrade.sh
