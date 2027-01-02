#!/usr/bin/env bash
# Stop a make target that this checkout must not run.
#
#     require.sh main  <target>   # only the main checkout
#     require.sh stack <target>   # main, or a worktree with its own database
#
# `stack` guards whatever starts, stops, builds or migrates containers: a light
# worktree has no Compose project of its own to do it in.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

NEED=$1
TARGET=$2

if is_main_checkout; then exit 0; fi

case "$NEED" in
  main)
    echo "FAIL: 'make $TARGET' runs only in the main checkout: monitoring and ngrok have one"
    echo "copy, and a full clean prunes the build cache every checkout shares. Here, use"
    echo "'make docker-run-core' (promoted worktrees) and 'make worktree-clean'."
    exit 1
    ;;
  stack)
    if has_own_stack; then
      require_own_project || exit 1
      exit 0
    fi
    echo "FAIL: this worktree has no Docker stack of its own, so it can't run 'make $TARGET'."
    echo "Run the app natively ('make dev-db', then 'Dev: All'), or give the worktree its"
    echo "own database and stack with 'make worktree-init'."
    exit 1
    ;;
  *)
    echo "FAIL: unknown requirement '$NEED' (main or stack)."
    exit 2
    ;;
esac
