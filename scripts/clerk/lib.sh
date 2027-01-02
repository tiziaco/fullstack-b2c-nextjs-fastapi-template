#!/usr/bin/env bash
# Shared helpers for scripts/clerk/*. Sourced, never executed.
#
#     source "$(dirname "$0")/lib.sh"

# shellcheck source=../lib/env.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/env.sh"

# Refuse to run against anything but a development instance. Guards the TARGET,
# not the credential — see the long note in seed-users.sh for why checking
# $CLERK_SECRET_KEY is the wrong test.
require_dev_instance() { # require_dev_instance <app id>
  if ! clerk apps list --json | jq -e --arg app "$1" '
    .[] | select(.application_id == $app) | .instances[]
    | select(.environment_type == "development") | .publishable_key
    | startswith("pk_test_")
  ' > /dev/null 2>&1; then
    echo "FAIL: $1 has no development instance issuing pk_test_ keys."
    echo "Check CLERK_APP_ID in the root .env against 'clerk apps list'."
    exit 1
  fi
}
