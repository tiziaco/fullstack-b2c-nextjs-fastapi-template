#!/usr/bin/env bash
# Stop this checkout's native dev servers: `make dev-kill`. Another checkout's
# servers, and Docker's, are named and left running.
#
#     dev_kill.sh <port ...>
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

echo "🛑 Stopping this checkout's native dev servers..."
stop_dev_servers "$@"
