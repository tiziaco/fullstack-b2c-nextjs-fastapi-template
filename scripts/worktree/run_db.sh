#!/usr/bin/env bash
# Start this checkout's development database: `make docker-run-db`.
#
# The checkout decides which one: main and a promoted worktree start their own, a
# light worktree starts main's. There is no other environment to choose: this
# Compose file has one database volume, so another env file would only restart the
# same database with settings that don't match it.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

if [ "${ENV:-development}" != development ]; then
  echo "FAIL: there is no $ENV database here: this stack has one, for development."
  echo "Drop ENV. For the staging or production stack, see 'make deploy-check'."
  exit 1
fi

if ! is_main_checkout && ! has_own_stack; then
  require_main_checkout || exit 1
  MAIN="$(main_checkout)"
  echo "==> This worktree uses the main checkout's database: starting it in $MAIN"
  # Main's own target, so its Compose file and settings are used. The calling make
  # exported this worktree's values, which would beat main's.
  exec env -u MAKEFLAGS -u MFLAGS -u MAKELEVEL -u COMPOSE_PROJECT_NAME -u COMPOSE_FILE \
    -u POSTGRES_PORT -u APP_ENV make -C "$MAIN" docker-run-db
fi

if ! is_main_checkout; then require_own_project || exit 1; fi

if [ ! -f "$SERVER_ENV" ]; then
  echo "FAIL: $SERVER_ENV not found. Copy server/.env.example to it and fill it in."
  exit 1
fi
POSTGRES_PORT="$(read_key "$SERVER_ENV" POSTGRES_PORT)"
export POSTGRES_PORT="${POSTGRES_PORT:-4906}"

# `--wait` blocks on the pg_isready healthcheck, so a caller that connects at once
# (a migration) doesn't race a cold start.
# Unquoted: DOCKER_COMPOSE may be the two-word "docker compose".
# shellcheck disable=SC2086
APP_ENV=development ${DOCKER_COMPOSE:-docker-compose} -f docker-compose.dev.yml \
  --env-file "$SERVER_ENV" up -d --wait db
echo ""
echo "✅ Database is running on localhost:$POSTGRES_PORT"
