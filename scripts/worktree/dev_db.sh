#!/usr/bin/env bash
# Make the development database ready for a native run: `make dev-db`.
#
# In main and in a promoted worktree, start it and apply migrations. A light
# worktree uses main's database and must neither start nor migrate it, so there
# this only checks that something listens on its port.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

if is_main_checkout || has_own_stack; then
  make docker-run-db ENV=development
  exec make -C server migrate ENV=development
fi

PORT="$(read_key "$SERVER_ENV" POSTGRES_PORT)"
if [ -z "$PORT" ]; then
  echo "FAIL: this worktree isn't set up. Run: make worktree-setup"
  exit 1
fi
if ! port_busy "$PORT"; then
  echo "FAIL: main's database isn't running on localhost:$PORT. Start it in $(main_checkout):"
  echo "   make docker-run-db"
  exit 1
fi
echo "✅ Using the main checkout's database on localhost:$PORT"
