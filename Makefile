.DEFAULT_GOAL := help
SHELL := /bin/bash

AGENT_CONFIG ?= agent/config.yaml
AWS_REGION ?= eu-central-1

.PHONY: help setup env up down logs agent agent-once agent-cloud aws-secrets test lint fmt

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

setup: ## Create virtualenvs for agent and api (with dev tools)
	cd agent && python3 -m venv .venv && .venv/bin/pip install -q -e '.[dev]'
	cd api && python3 -m venv .venv && .venv/bin/pip install -q -e '.[dev]'

env: ## Create .env with random secrets and agent/config.yaml (if missing)
	@test -f .env || { \
	  echo "NETPULSE_API_TOKEN=$$(openssl rand -hex 32)" > .env; \
	  echo "GRAFANA_ADMIN_PASSWORD=$$(openssl rand -base64 18)" >> .env; \
	  echo "created .env"; }
	@test -f $(AGENT_CONFIG) || { cp agent/config.example.yaml $(AGENT_CONFIG); echo "created $(AGENT_CONFIG): set your router IP"; }

up: ## Build and start the whole stack
	docker compose up -d --build
	@set -a; source .env; set +a; \
	echo "Grafana:    http://localhost:$${NETPULSE_PORT:-3000}  (admin / GRAFANA_ADMIN_PASSWORD from .env)"; \
	echo "Prometheus: http://localhost:$${NETPULSE_PROMETHEUS_PORT:-9090}"; \
	echo "API docs:   http://localhost:$${NETPULSE_PORT:-3000}/ingest/docs"

down: ## Stop and remove everything (data is not kept)
	docker compose down -v

logs: ## Follow container logs
	docker compose logs -f

agent: ## Run the agent against the local API (Ctrl+C to stop)
	@set -a; source .env; set +a; \
	NETPULSE_TOKEN=$$NETPULSE_API_TOKEN \
	NETPULSE_API_URL=http://localhost:$${NETPULSE_PORT:-3000} \
	agent/.venv/bin/netpulse-agent --config $(AGENT_CONFIG)

agent-once: ## Collect once and print the payload (sends nothing)
	agent/.venv/bin/netpulse-agent --config $(AGENT_CONFIG) --once

agent-cloud: ## Run the agent against the AWS deployment (Ctrl+C to stop)
	@set -a; source .env; set +a; \
	url=$$(aws apigatewayv2 get-apis --region $(AWS_REGION) --query "Items[?Name=='netpulse'].ApiEndpoint | [0]" --output text) || exit 1; \
	[[ "$$url" == https://* ]] || { echo "netpulse API not found in $(AWS_REGION): run the deploy workflow first"; exit 1; }; \
	echo "Grafana: $$url"; \
	NETPULSE_TOKEN=$$NETPULSE_API_TOKEN NETPULSE_API_URL=$$url \
	agent/.venv/bin/netpulse-agent --config $(AGENT_CONFIG)

aws-secrets: ## Copy the token and Grafana password from .env to AWS SSM (encrypted)
	@set -a; source .env; set +a; \
	aws ssm put-parameter --region $(AWS_REGION) --overwrite --type SecureString --name /netpulse/app/api-token --value "$$NETPULSE_API_TOKEN" >/dev/null && \
	aws ssm put-parameter --region $(AWS_REGION) --overwrite --type SecureString --name /netpulse/app/grafana-admin-password --value "$$GRAFANA_ADMIN_PASSWORD" >/dev/null && \
	echo "stored /netpulse/app/api-token and /netpulse/app/grafana-admin-password"

test: ## Run all unit tests
	cd api && .venv/bin/pytest -q
	cd agent && .venv/bin/pytest -q

lint: ## Lint Python and check Terraform formatting
	cd api && .venv/bin/ruff check . && .venv/bin/ruff format --check .
	cd agent && .venv/bin/ruff check . && .venv/bin/ruff format --check .
	terraform fmt -check -recursive terraform

fmt: ## Auto-format Python and Terraform
	cd api && .venv/bin/ruff format . && .venv/bin/ruff check --fix .
	cd agent && .venv/bin/ruff format . && .venv/bin/ruff check --fix .
	terraform fmt -recursive terraform
