.PHONY: help dev-preflight dev-db dev-web dev-kill dev-tunnel worktree-new worktree-setup worktree-init worktree-clean guard-main guard-stack test-scripts check check-server check-web test-web gen-contract check-contract deploy-check clerk-bootstrap-env clerk-bootstrap-oauth clerk-pull-config clerk-apply-config clerk-check-config clerk-seed-users docker-build docker-build-web docker-build-api docker-run docker-run-core docker-run-db docker-migrate docker-migrate-status docker-stop docker-logs docker-logs-core clean rebuild rebuild-core

DOCKER_COMPOSE ?= docker-compose
COMPOSE_FILE ?= docker-compose.dev.yml
# Host ports sit in one 49xx block, clear of what other projects on the machine
# reach for (3000, 5432, 8000, 8080, 9090). Each base ends in its own digit, so a
# worktree slot (+10·N) owns one decade. These are host-side bindings only: inside
# Docker the server still listens on 8000 and the web app on 3000, so the
# healthcheck, the prometheus target and `server:8000` are unaffected. Overridable
# in the root .env. Postgres (4906) is read from server/.env.<env> below.
WEB_HOST_PORT ?= 4900
API_HOST_PORT ?= 4904
# Monitoring, published only by `make docker-run`, which runs only in main.
GRAFANA_HOST_PORT ?= 4907
PROMETHEUS_HOST_PORT ?= 4908
CADVISOR_HOST_PORT ?= 4909
ENV ?= development
# Which server/.env.<env> `make deploy-check` runs the deploy stack against.
DEPLOY_ENV ?= staging
# Name for the Clerk application `make clerk-bootstrap-env` creates. Its id lands
# in the root .env as CLERK_APP_ID, which every other clerk-* target reads.
CLERK_APP_NAME ?= B2C Template Dev

# Load root .env (APP_ENV, GRAFANA_ADMIN_PASSWORD, …) so Docker Compose picks
# them up even when --env-file points to a service-specific file. Optional:
# a missing .env still lets targets that don't need it (e.g. docker-run-core,
# which has no grafana) run; docker-run/docker-logs/docker-stop/clean, which
# start grafana, fail with compose's own clear
# "GRAFANA_ADMIN_PASSWORD is required" instead of a bare `make` error.
-include .env
-include web-app/apps/web/.env.local
.EXPORT_ALL_VARIABLES:

# Host port for postgres: the server's POSTGRES_PORT, read here because Compose
# publishes db on it and only sees what this Makefile exports.
POSTGRES_PORT := $(or $(shell sed -nE 's/^[[:space:]]*(export[[:space:]]+)?POSTGRES_PORT=[^0-9]*([0-9]+).*/\2/p' server/.env.$(or $(APP_ENV),development) 2>/dev/null | tail -n 1),4906)

# Default target
help:
	@echo "Native Dev Commands (no Docker for the app processes):"
	@echo "  make dev-preflight      - Check ports $(WEB_HOST_PORT)/$(API_HOST_PORT) are free"
	@echo "  make dev-db             - Start the database and migrate it; in a light worktree, check that main's is up"
	@echo "  make dev-web            - Web app (next dev) on port $(WEB_HOST_PORT)"
	@echo "  make dev-kill           - Kill whatever listens on $(WEB_HOST_PORT), $(API_HOST_PORT) and 4040"
	@echo "  make dev-tunnel         - ngrok tunnel from NGROK_DOMAIN to localhost:$(API_HOST_PORT)"
	@echo ""
	@echo "Parallel worktrees (the worktrees skill):"
	@echo "  make worktree-new NAME=<name> [BRANCH=<branch>] [PROMOTE=1 [COPY_DATA=1]]"
	@echo "                          - Create .claude/worktrees/<name> on BRANCH (default feat/<name>) and set it up"
	@echo "  make worktree-setup     - In a linked worktree: env files, its own ports, deps; main's database"
	@echo "  make worktree-init [COPY_DATA=1]"
	@echo "                          - In a linked worktree: promote it to its own database (before a migration, or for"
	@echo "                            Docker), empty or with a copy of main's data"
	@echo "  make worktree-clean     - In a linked worktree: stop its dev servers, remove its containers, volume, images"
	@echo ""
	@echo "Checks:"
	@echo "  make check              - Lint and format-check both sides (what the pre-push hook runs)"
	@echo "  make check-server       - ruff check + ruff format --check"
	@echo "  make check-web          - pnpm lint + pnpm format:check"
	@echo "  make test-web           - Vitest unit and component tests (web-app)"
	@echo "  make test-scripts       - Tests of scripts/worktree (no Docker)"
	@echo ""
	@echo "Contract:"
	@echo "  make gen-contract       - Re-export openapi.json and regenerate the typed API client"
	@echo "  make check-contract     - Fail if openapi.json or the generated client is stale"
	@echo "  make deploy-check       - Verify docker-compose.prod.yml builds and runs (DEPLOY_ENV=staging)"
	@echo ""
	@echo "Clerk (development instance only — needs network and a Clerk login):"
	@echo "  make clerk-bootstrap-env  - Create the app and write its keys to the three env files"
	@echo "  make clerk-apply-config   - Apply scripts/clerk/config.json to the instance"
	@echo "  make clerk-check-config   - Fail if the instance has drifted from the committed baseline"
	@echo "  make clerk-pull-config    - Refresh the baseline from the instance"
	@echo "  make clerk-seed-users     - Create the dev users in scripts/clerk/dev-users.json"
	@echo "  make clerk-bootstrap-oauth - Register the OAuth client behind Swagger's Authorize button (optional)"
	@echo ""
	@echo "Build Commands:"
	@echo "  make docker-build       - Build all services (web-app, server)"
	@echo "  make docker-build-web   - Build web only"
	@echo "  make docker-build-api   - Build server service only"
	@echo ""
	@echo "Up/Down Commands:"
	@echo "  make docker-run         - Start full stack (web-app, server, db, prometheus, grafana, cadvisor, ngrok)"
	@echo "  make docker-run-core    - Start core services only (web-app, server, db)"
	@echo "  make docker-run-db      - Start database only (requires ENV)"
	@echo "  make docker-stop        - Stop all services"
	@echo ""
	@echo "Migrations:"
	@echo "  make docker-migrate     - Apply Alembic migrations (one-shot container)"
	@echo "  make docker-migrate-status - Show the database's current revision"
	@echo ""
	@echo "Logs & Utils:"
	@echo "  make docker-logs        - Follow logs for all services"
	@echo "  make docker-logs-core   - Follow logs for core services"
	@echo "  make rebuild            - Clean, build, and start full stack"
	@echo "  make rebuild-core       - Clean, build, and start core stack"
	@echo "  make clean              - Stop and remove all services, volumes, networks"
	@echo ""
	@echo "Environment:"
	@echo "  ENV=development (default) | staging | production"

# Native dev helpers — run the app on the host instead of in Compose.
# Mutually exclusive with the Docker path: same host ports, same NGROK_DOMAIN.

# -sTCP:LISTEN matters: a bare `lsof -ti :PORT` also matches outbound
# connections and dead CLOSED sockets, neither of which blocks a bind.
dev-preflight:
	@for port in $(WEB_HOST_PORT) $(API_HOST_PORT); do \
		pids=$$(lsof -ti :$$port -sTCP:LISTEN 2>/dev/null); \
		if [ -n "$$pids" ]; then \
			echo "❌ Port $$port is already in use (PIDs: $$pids)."; \
			echo "   The Docker stack publishes $(WEB_HOST_PORT) and $(API_HOST_PORT) — run 'make docker-stop',"; \
			echo "   or 'make dev-kill' if a previous native run is still alive."; \
			exit 1; \
		fi; \
	done
	@echo "✅ Ports $(WEB_HOST_PORT), $(API_HOST_PORT) are free"

dev-db:
	@./scripts/worktree/dev_db.sh

# Through make rather than `pnpm dev:web` directly: only the Makefile has read
# the root .env that says which port this checkout owns.
dev-web:
	@cd web-app && PORT=$(WEB_HOST_PORT) pnpm dev:web

# 4040 is dev-tunnel's ngrok inspector.
dev-kill:
	@for port in $(WEB_HOST_PORT) $(API_HOST_PORT) 4040; do \
		pids=$$(lsof -ti :$$port -sTCP:LISTEN 2>/dev/null); \
		if [ -n "$$pids" ]; then \
			echo "Killing port $$port (PIDs: $$pids)"; \
			echo "$$pids" | xargs kill -9; \
		else \
			echo "Port $$port: nothing running"; \
		fi; \
	done

# Host-side tunnel. The compose `ngrok` service forwards to `server:8000`,
# which only resolves on the compose network — hence a separate target.
# Vars come from the root .env via `-include`, not from your shell.
# --authtoken is load-bearing: ~/Library/Application Support/ngrok/ngrok.yml
# beats $NGROK_AUTHTOKEN, so a stale token there fails with ERR_NGROK_320.
dev-tunnel:
	@if [ -z "$(NGROK_DOMAIN)" ]; then \
		echo "NGROK_DOMAIN is not set. Add it to the root .env."; \
		echo "See docs/setup/clerk-webhooks.md for how to claim a static domain."; \
		exit 1; \
	fi
	@if [ -z "$(NGROK_AUTHTOKEN)" ]; then \
		echo "NGROK_AUTHTOKEN is not set. Add it to the root .env."; \
		echo "Copy it from the ngrok dashboard's 'Your Authtoken' page."; \
		exit 1; \
	fi
	@case "$(NGROK_AUTHTOKEN)" in \
		rd_*|cr_*|ak_*|ep_*) \
			echo "NGROK_AUTHTOKEN looks like a resource ID, not an authtoken."; \
			echo "  rd_ = reserved domain, cr_ = credential, ak_ = API key, ep_ = endpoint."; \
			echo "  The authtoken is ~49 characters with no prefix. Copy it from the"; \
			echo "  ngrok dashboard's 'Your Authtoken' page, in the workspace that owns"; \
			echo "  $(NGROK_DOMAIN)."; \
			exit 1;; \
	esac
	@echo "🌐 Tunnelling https://$(NGROK_DOMAIN) -> localhost:$(API_HOST_PORT)"
	@ngrok http $(API_HOST_PORT) --url=https://$(NGROK_DOMAIN) --authtoken $(NGROK_AUTHTOKEN)

# A linked git worktree runs on its own ports and shares the main checkout's
# database after setup; it has its own stack after init. The logic is in
# scripts/worktree/lib.sh.
worktree-new:
	@./scripts/worktree/new.sh "$(NAME)" "$(BRANCH)" "$(PROMOTE)"

worktree-setup:
	@./scripts/worktree/setup.sh

# COPY_DATA reaches the script through .EXPORT_ALL_VARIABLES.
worktree-init:
	@./scripts/worktree/init.sh

worktree-clean:
	@./scripts/worktree/clean.sh

# First in the prerequisites of whatever a linked worktree must not run: always
# (guard-main), or until it has its own stack (guard-stack).
guard-main:
	@./scripts/worktree/require.sh main "$(MAKECMDGOALS)"

guard-stack:
	@./scripts/worktree/require.sh stack "$(MAKECMDGOALS)"

# Read-only checks: nothing here rewrites a file. `make format` (server) and
# `pnpm format` (web-app) are the fixers. The pre-push hook runs the side
# whose files changed; run `make check` by hand to run both.
check: check-server check-web

check-server:
	@cd server && uv run ruff check . && uv run ruff format --check .

check-web:
	@cd web-app && pnpm -s lint && pnpm -s format:check

# Tests are a separate category from `check`, which is read-only lint/format.
# The server side is `cd server && make test`; this is the web equivalent.
# Nothing gates on it yet — no CI step and no pre-push hook.
#
# No NODE_ENV here on purpose: this Makefile `-include`s and exports
# web-app/apps/web/.env.local, so whatever that file holds lands in the test
# process. vitest.config.mts pins NODE_ENV=test for every entry point instead.
test-web:
	@cd web-app && pnpm -s test

test-scripts:
	@./scripts/worktree/test.sh

# The OpenAPI spec and the generated API client are committed artifacts. This
# regenerates both and fails if the committed versions are stale.
gen-contract:
	@./scripts/gen-contract.sh

check-contract:
	@./scripts/check-contract.sh

# Clerk instance setup and dev-user seeding, against the development instance only.
# Unlike check-contract, these need the network and a `clerk auth login`, so none of
# them is wired into `make check` or either git hook — they cannot run on a fresh
# clone, in CI, or offline. CLERK_APP_ID comes from the root .env via the -include
# above; clerk-bootstrap-env is what puts it there.
clerk-bootstrap-env:
	@CLERK_APP_NAME="$(CLERK_APP_NAME)" ./scripts/clerk/bootstrap-env.sh

# Optional, and separate from clerk-bootstrap-env because the Authorize button on
# /docs is the only thing that reads what it writes — and because bootstrap-env
# refuses to run once CLERK_APP_ID is set, which is every run after the first.
clerk-bootstrap-oauth:
	@./scripts/clerk/bootstrap-oauth.sh

clerk-pull-config:
	@./scripts/clerk/pull-config.sh

clerk-apply-config:
	@./scripts/clerk/apply-config.sh

clerk-check-config:
	@./scripts/clerk/check-config.sh

clerk-seed-users:
	@./scripts/clerk/seed-users.sh

# Verify the deploy compose file without a deployment target. Runs under its
# own compose project so a running dev stack is untouched, and tears itself
# down. DEPLOY_ENV selects the server env file (staging by default) — note
# this is separate from ENV, which the dev targets use.
deploy-check:
	@DEPLOY_ENV=$(DEPLOY_ENV) ./scripts/deploy-check.sh

# An image is a shippable artifact and must be internally consistent: the web
# image bakes in packages/api-client/src/generated and the server image bakes in
# server/app/, both from this working tree. If they disagree, the running stack
# is wrong in a way nothing announces at runtime. `check-contract` rather than
# `gen-contract` on purpose — at build time you want to be told, so the
# regenerated files land in a commit instead of being baked in from an
# uncommitted tree. It regenerates before failing, so on a red build the
# corrected files are already in the tree, ready to inspect and commit.
#
# Deliberately NOT wired into docker-run or the VS Code "Dev:" chain: exporting
# the spec imports app.main, so a half-finished refactor would block the stack
# from starting. Drift is the normal state while a route is being written.
docker-build docker-build-web: guard-stack check-contract

# Build commands
# `migrate` is intentionally absent from these service lists: it shares
# `server`'s image tag (${COMPOSE_PROJECT_NAME}-server), so building `server`
# refreshes both and they can never run different code.
docker-build:
	@echo "🔨 Building all services..."
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) build web server
	@echo "✅ All services built"

docker-build-web:
	@echo "🔨 Building web-app service..."
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) build web
	@echo "✅ web-app built"

docker-build-api: guard-stack
	@echo "🔨 Building server service..."
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) build server
	@echo "✅ server built"

# Full stack - all services including monitoring
docker-run: guard-main
	@echo "🚀 Starting full stack (development mode)"
	@echo "Services: web, server, db, prometheus, grafana, cadvisor, ngrok"
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) up -d
	@echo ""
	@echo "✅ Full stack is running!"
	@echo "   Web App:             http://localhost:$(WEB_HOST_PORT)"
	@echo "   Server:              http://localhost:$(API_HOST_PORT)"
	@echo "   Prometheus:          http://localhost:$(PROMETHEUS_HOST_PORT)"
	@echo "   Grafana:             http://localhost:$(GRAFANA_HOST_PORT) (admin / GRAFANA_ADMIN_PASSWORD)"
	@echo "   cAdvisor:            http://localhost:$(CADVISOR_HOST_PORT)"
	@echo "   Database:            localhost:$(POSTGRES_PORT)"

# Core stack - essential services only (no monitoring)
# `migrate` is not in the service list because compose starts the full
# depends_on closure of the requested services: it runs, and must exit 0,
# before `server` starts.
docker-run-core: guard-stack
	@echo "🚀 Starting core stack (essential services only)"
	@echo "Services: web, server, db"
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) up -d web server db
	@echo ""
	@echo "✅ Core stack is running!"
	@echo "   Web App:             http://localhost:$(WEB_HOST_PORT)"
	@echo "   Server:              http://localhost:$(API_HOST_PORT)"
	@echo "   Database:            localhost:$(POSTGRES_PORT)"

# Database only - for local development
# `--wait` blocks on the pg_isready healthcheck so callers that connect
# immediately (e.g. `make migrate`) don't race a cold start.
docker-run-db: guard-stack
	@if [ -z "$(ENV)" ]; then \
		echo "ENV is not set. Usage: make docker-run-db ENV=development|staging|production"; \
		exit 1; \
	fi
	@if [ "$(ENV)" != "development" ] && [ "$(ENV)" != "staging" ] && [ "$(ENV)" != "production" ]; then \
		echo "ENV is not valid. Must be one of: development, staging, production"; \
		exit 1; \
	fi
	@ENV_FILE=server/.env.$(ENV); \
	if [ ! -f $$ENV_FILE ]; then \
		echo "Environment file $$ENV_FILE not found. Please create it."; \
		exit 1; \
	fi; \
	APP_ENV=$(ENV) $(DOCKER_COMPOSE) -f $(COMPOSE_FILE) --env-file $$ENV_FILE up -d --wait db
	@echo ""
	@echo "✅ Database is running!"
	@echo "   Database:            localhost:$(POSTGRES_PORT)"

# Migrations
# The `docker-run*` targets already apply migrations via the `migrate` service,
# which `server` depends on. These targets are for applying or inspecting
# migrations on demand without starting the app.
docker-migrate: guard-stack
	@echo "🗄  Applying database migrations..."
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) run --rm --build migrate
	@echo "✅ Migrations applied"

docker-migrate-status: guard-stack
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) run --rm migrate python -m alembic current

# Stop all services
docker-stop: guard-stack
	@echo "📛 Stopping all services..."
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) down
	@echo "✅ All services stopped"

# View logs
docker-logs:
	@echo "📋 Following logs for all services..."
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) logs -f

docker-logs-core:
	@echo "📋 Following logs for core stack..."
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) logs -f web server migrate db

# Clean up everything
clean: guard-main
	@echo "🧹 Performing full cleanup (containers, images, cache, volumes)..."
	@$(DOCKER_COMPOSE) -f $(COMPOSE_FILE) down -v
	@docker rmi -f $$($(DOCKER_COMPOSE) -f $(COMPOSE_FILE) images -q 2>/dev/null) 2>/dev/null || true
	@docker builder prune -af
	@echo "✅ Full cleanup complete"

# Rebuild and start fresh. Main only, through clean's guard.
rebuild: clean docker-run

rebuild-core: clean docker-run-core
