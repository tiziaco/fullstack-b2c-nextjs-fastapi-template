#!/usr/bin/env bash
# Make the development database ready for a native run: `make dev-db`.
#
# In main and in a promoted worktree, start it and apply migrations. A light
# worktree starts main's database and must never migrate it.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

if is_main_checkout || has_own_stack; then
  make docker-run-db
  exec make -C server migrate ENV=development
fi

require_main_checkout || exit 1
PORT="$(read_key "$SERVER_ENV" POSTGRES_PORT)"
if [ -z "$PORT" ]; then
  echo "FAIL: this worktree isn't set up. Run: make worktree-setup"
  exit 1
fi
MAIN_PORT="$(base_port "$(main_checkout)" "$SERVER_ENV" POSTGRES_PORT 4906)"
if [ "$PORT" != "$MAIN_PORT" ]; then
  echo "FAIL: main's database moved to port $MAIN_PORT; this worktree still uses $PORT."
  echo "Run: make worktree-setup"
  exit 1
fi
exec make docker-run-db
