#!/usr/bin/env bash
# Copy the main checkout's development database, schema and rows, into this
# promoted worktree's empty one. Run through `make worktree-init COPY_DATA=1`.
#
# Only reads main's database. pg_dump and psql run inside the two containers
# with the credentials those already have, so none is read or printed here.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

if is_main_checkout || ! has_own_stack; then
  echo "FAIL: this checkout has no database of its own to copy into."
  echo "In a linked worktree, run: make worktree-init COPY_DATA=1"
  exit 1
fi

db_container() { # db_container <compose project>
  docker ps -q --filter "label=com.docker.compose.project=$1" \
    --filter "label=com.docker.compose.service=db" | head -n 1
}

RETRY="This worktree is promoted; nothing was copied. Then re-run: make worktree-init COPY_DATA=1"

SOURCE="$(db_container "$(project_prefix)")"
if [ -z "$SOURCE" ]; then
  echo "FAIL: main's database isn't running. Start it in $(main_checkout):"
  echo "   make docker-run-db"
  echo "$RETRY"
  exit 1
fi

echo "==> Starting this worktree's database"
make docker-run-db ENV=development
TARGET="$(db_container "$(read_key "$ROOT_ENV" COMPOSE_PROJECT_NAME)")"
if [ -z "$TARGET" ]; then
  echo "FAIL: this worktree's database did not start."
  exit 1
fi

TABLES="$(docker exec "$TARGET" sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc "SELECT count(*) FROM information_schema.tables WHERE table_schema NOT IN ('"'pg_catalog', 'information_schema'"')"')"
if [ "$TABLES" != 0 ]; then
  echo "FAIL: this worktree's database already has $TABLES tables; nothing was copied."
  echo "To replace them, run 'make worktree-clean' (it deletes this worktree's database),"
  echo "then: make worktree-init COPY_DATA=1"
  exit 1
fi

# Through a file, not a pipe: psql can't tell a dump that died midway from a
# finished one, and would commit the part it got. mktemp makes it private.
DUMP="$(mktemp)"
trap 'rm -f "$DUMP"' EXIT
echo "==> Copying main's data"
if ! docker exec "$SOURCE" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner --no-privileges' > "$DUMP"; then
  echo "FAIL: pg_dump failed on main's database. $RETRY"
  exit 1
fi
if ! docker exec -i "$TARGET" sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q -v ON_ERROR_STOP=1 --single-transaction' < "$DUMP" > /dev/null; then
  echo "FAIL: the restore failed and was rolled back. $RETRY"
  exit 1
fi
echo "    done"
