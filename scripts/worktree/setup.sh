#!/usr/bin/env bash
# Make a linked git worktree ready to work in: env files, its own web and API
# ports, and installed dependencies. It starts nothing and uses the main
# checkout's database until `make worktree-init` gives it one of its own.
#
# Safe on every new worktree, by hand or from a tool's setup hook (orca.yaml).
#
# Idempotent.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

if is_main_checkout; then
  echo "FAIL: this is the main checkout. It is slot 0 and needs no setup."
  echo "Create a worktree with: make worktree-new NAME=<name>"
  exit 1
fi

prepare_worktree

echo ""
if [ -z "$SLOT" ]; then
  echo "⚠️  no free slot between 1 and $MAX_SLOT: this worktree has main's ports, so it can't"
  echo "   run the app while main does. Editing and tests work. Remove a finished"
  echo "   worktree ('make worktree-clean', then 'git worktree remove') and re-run this."
fi
cat <<EOT
✅ Worktree ready${SLOT:+: slot $SLOT}

   Web app:     http://localhost:$WEB_PORT
   API server:  http://localhost:$API_PORT   (Swagger: /docs)
EOT
if has_own_stack; then
  echo "   PostgreSQL:  localhost:$DB_PORT   (its own)"
else
  cat <<EOT
   PostgreSQL:  localhost:$DB_PORT   (the main checkout's, shared)

Run it natively: 'Dev: All' in VS Code, or
   make dev-db   |   make -C server dev   |   make dev-web

Before a migration, or to run it in Docker, give it its own database:
   make worktree-init                (empty)
   make worktree-init COPY_DATA=1    (a copy of main's)
EOT
fi
