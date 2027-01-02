#!/usr/bin/env bash
# Promote a linked git worktree: give it its own database and its own Compose
# project. Until this runs it uses the main checkout's database. Run it before
# writing or running a migration, and before running the app in Docker. Its web
# and API ports don't change.
#
# Runs everything setup.sh does first, so it also works on a fresh worktree.
#
# COPY_DATA=1 also starts the new database and copies main's data into it.
#
# Idempotent.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

if is_main_checkout; then
  echo "FAIL: this is the main checkout. It is slot 0 and needs no init."
  echo "Create a worktree with: make worktree-new NAME=<name>"
  exit 1
fi

prepare_worktree

if [ -z "$SLOT" ]; then
  echo "FAIL: no free slot between 1 and $MAX_SLOT, so there is no port for a database."
  echo "Remove a finished worktree ('make worktree-clean', then 'git worktree remove')."
  exit 1
fi

# ── Compose project ──────────────────────────────────────────────────────────
if has_own_stack; then
  # Settled once. Orca can rename the folder later, and a name derived again
  # would leave the database volume behind under the old one.
  PROJECT="$(read_key "$ROOT_ENV" COMPOSE_PROJECT_NAME)"
else
  NAME="$(normalize_project_name "$(basename "$(pwd -P)")")"
  PROJECT="$(project_prefix)-${NAME:-slot$SLOT}"

  # Two worktrees with one project name would share a database volume.
  while IFS= read -r path; do
    is_here "$path" && continue
    if [ "$(read_key "$path/$ROOT_ENV" COMPOSE_PROJECT_NAME)" = "$PROJECT" ]; then
      echo "FAIL: $path already uses COMPOSE_PROJECT_NAME=$PROJECT."
      echo "Rename this worktree's directory ('git worktree move') and re-run."
      exit 1
    fi
  done < <(worktrees)

  # The project namespace is host-wide: `<prefix>-<dir>` can be another
  # project's name, whose volume worktree-clean's `down -v` would then delete.
  if ! docker info > /dev/null 2>&1; then
    echo "FAIL: Docker is unreachable, so init can't check that compose project $PROJECT is"
    echo "unused. Start Docker and re-run."
    exit 1
  fi
  label="label=com.docker.compose.project=$PROJECT"
  owned="$(docker ps -a --filter "$label" --format '{{.Names}}'; docker volume ls -q --filter "$label")"
  if [ -n "$owned" ]; then
    echo "FAIL: Docker already has containers or volumes under compose project $PROJECT:"
    echo "$owned" | sed 's/^/    /'
    echo "Rename this worktree's directory ('git worktree move') and re-run. Only if they"
    echo "are left over from a worktree you deleted, remove them ('docker rm -f',"
    echo "'docker volume rm') and re-run."
    exit 1
  fi

  # WORKTREE_DB last: until it says `own`, the migration guard and the Docker
  # targets still refuse, so an interrupted run can't reach main's database.
  DB_PORT=$((DB_PORT + STEP * SLOT))
  upsert "$ROOT_ENV" COMPOSE_PROJECT_NAME "$PROJECT"
  upsert "$SERVER_ENV" POSTGRES_PORT "$DB_PORT"
  upsert "$SERVER_ENV" WORKTREE_DB own

  # A running API keeps main's port: it is in the process's environment, which
  # --reload never reads again.
  echo "==> Stopping this worktree's API, which would stay on main's database"
  stop_dev_servers "$API_PORT"
fi

if [ "${COPY_DATA:-}" = 1 ]; then "$SCRIPT_DIR/copy_data.sh"; fi

cat <<EOT

✅ Worktree promoted: slot $SLOT, compose project $PROJECT

   Web app:     http://localhost:$WEB_PORT
   API server:  http://localhost:$API_PORT   (Swagger: /docs)
   PostgreSQL:  localhost:$DB_PORT   (its own)

Start the API again if it was running. Next, natively ('Dev: All' in VS Code), or
   make dev-db   |   make -C server dev   |   make dev-web
Or in Docker:
   make docker-run-core

Before removing this worktree, run 'make worktree-clean' so its database volume
and images go with it.
EOT
