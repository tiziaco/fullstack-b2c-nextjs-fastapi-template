#!/usr/bin/env bash
# Tear down what a worktree runs before the worktree is removed: its native dev
# servers and, when it is promoted, its containers, network, volumes and the
# images it built. Main's database is never touched.
#
# `git worktree remove` deletes only the directory; without this a promoted
# worktree's volume and images outlive it with nothing naming them. Never
# `docker builder prune` (unlike `make clean`): every checkout shares that cache.
#
# Safe on every linked worktree, so a tool's delete hook (orca.yaml) can run it.
# Run through `make worktree-clean`: compose interpolates the whole file even
# for `down`, and the Makefile exports the variables it requires.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/../.."

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

if is_main_checkout; then
  echo "FAIL: this is the main checkout. Use 'make docker-stop' or 'make clean' here."
  exit 1
fi

HERE="$(pwd -P)"

# ── Native dev servers ───────────────────────────────────────────────────────
# Closing a VS Code terminal does not reliably end uvicorn's reloader or
# next-server, and once the directory is gone nothing points at them. 4040 is
# dev-tunnel's ngrok inspector.
echo "🛑 Stopping this worktree's native dev servers..."
# Unquoted: a port is empty when setup never ran.
# shellcheck disable=SC2046
stop_dev_servers $(read_key "$ROOT_ENV" WEB_HOST_PORT) $(read_key "$ROOT_ENV" API_HOST_PORT) 4040

if ! has_own_stack; then
  echo "✅ This worktree uses the main checkout's database: nothing else to remove."
  exit 0
fi

# ── Its Docker stack ─────────────────────────────────────────────────────────
require_main_checkout || exit 1
PREFIX="$(project_prefix)"
PROJECT="$(read_key "$ROOT_ENV" COMPOSE_PROJECT_NAME)"
case "$PROJECT" in
  "$PREFIX"-?*) ;;
  *)
    echo "FAIL: COMPOSE_PROJECT_NAME is '$PROJECT', not a worktree project ($PREFIX-<name>)."
    echo "Nothing was removed from Docker."
    exit 1
    ;;
esac

# The project name is host-wide. Compose labels each container with the directory
# of its compose file; one from another live directory means the name is shared,
# and `down -v` would delete that project's volumes. A directory that no longer
# exists is this worktree's own, from before it was renamed. So is one that a newer
# worktree took over: init never gives two worktrees the same project.
reused_by_worktree() { # reused_by_worktree <dir>
  [ -f "$1/.git" ] && worktrees | grep -qxF "$(cd "$1" && pwd -P)" &&
    [ "$(read_key "$1/$ROOT_ENV" COMPOSE_PROJECT_NAME)" != "$PROJECT" ]
}
dirs="$(docker ps -a --filter "label=com.docker.compose.project=$PROJECT" \
  --format '{{.Label "com.docker.compose.project.working_dir"}}' | sort -u)"
while IFS= read -r dir; do
  if [ -n "$dir" ] && [ -d "$dir" ] && [ "$(cd "$dir" && pwd -P)" != "$HERE" ] && ! reused_by_worktree "$dir"; then
    echo "FAIL: compose project $PROJECT has containers from $dir,"
    echo "not this worktree ($HERE). Nothing was removed from Docker."
    exit 1
  fi
done <<< "$dirs"

echo "🧹 Removing compose project $PROJECT (containers, network, volumes)..."
# Unquoted: DOCKER_COMPOSE may be the two-word "docker compose".
# shellcheck disable=SC2086
${DOCKER_COMPOSE:-docker-compose} -p "$PROJECT" -f docker-compose.dev.yml down -v --remove-orphans

# Not `down --rmi all`, which also removes pulled images (pgvector) main uses.
# Only the two this project built.
for image in "$PROJECT-server" "$PROJECT-web"; do
  if docker image inspect "$image" > /dev/null 2>&1; then
    docker image rm "$image" > /dev/null && echo "    removed image $image"
  fi
done

echo "✅ $PROJECT removed. 'git worktree remove' can follow."
