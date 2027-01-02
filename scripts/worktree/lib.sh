#!/usr/bin/env bash
# Helpers shared by scripts/worktree/*. Sourced, never executed. Callers cd to
# their checkout's root first: every path here is relative to it.
#
# A linked worktree always gets a slot, which gives it its own web and API
# ports. Its database is main's (WORKTREE_DB=shared) until `make worktree-init`
# gives it its own (WORKTREE_DB=own).

# shellcheck source=../lib/env.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/env.sh"

ROOT_ENV=.env
SERVER_ENV=server/.env.development
WEB_ENV=web-app/apps/web/.env.local

# Slot N owns main's port + 10N. Slot 10 would reach the next block of 100.
STEP=10
MAX_SLOT=9

# The first entry of `git worktree list` is always the main checkout.
main_checkout() {
  git worktree list --porcelain | awk '/^worktree /{ print substr($0, 10); exit }'
}

# Only the main checkout's git dir is the common dir. When git can't answer, a
# `.git` file still marks a worktree (main's folder was moved), which must never
# pass for main; a downloaded copy has no `.git` and counts as main.
is_main_checkout() {
  local git_dir
  git_dir="$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)" || { [ ! -f .git ]; return; }
  [ "$git_dir" = "$(git rev-parse --path-format=absolute --git-common-dir)" ]
}

require_main_checkout() {
  [ -z "$(main_checkout 2>/dev/null)" ] || return 0
  echo "FAIL: git can't find the main checkout, so its folder was probably moved. There, run:"
  echo "   git worktree repair '$(pwd -P)'"
  return 1
}

worktrees() { git worktree list --porcelain | awk '/^worktree /{ print substr($0, 10) }'; }
is_here() { [ "$(cd "$1" 2>/dev/null && pwd -P)" = "$(pwd -P)" ]; }
port_busy() { lsof -ti ":$1" -sTCP:LISTEN > /dev/null 2>&1; }

# The checkout a directory belongs to: the nearest parent with a `.git`. Worktrees
# can sit inside main's folder, so being under a checkout doesn't make it that one's.
checkout_of() { # checkout_of <physical dir>
  local d=$1 here
  here="$(pwd -P)"
  while [ -n "$d" ] && [ "$d" != "$here" ] && [ ! -e "$d/.git" ]; do d="${d%/*}"; done
  echo "$d"
}

# A port match is not proof of ownership: only processes whose cwd is in this
# checkout are stopped. Another checkout can listen on the same port when no slot
# was free, and Docker's own process holds the ports it publishes.
stop_dev_servers() { # stop_dev_servers <port ...>
  local port pid cwd pids=() alive=()
  for port in "$@"; do
    for pid in $(lsof -ti ":$port" -sTCP:LISTEN 2>/dev/null || true); do
      cwd="$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')"
      if [ "$(checkout_of "$cwd")" = "$(pwd -P)" ]; then
        pids+=("$pid")
        echo "    stopping PID $pid on port $port"
      else
        echo "    leaving PID $pid on port $port alone: it runs from ${cwd:-an unknown directory}"
      fi
    done
  done
  if [ ${#pids[@]} -eq 0 ]; then
    echo "    none running"
    return 0
  fi
  # TERM so uvicorn and Next shut down cleanly; KILL what is left after 5 s.
  kill "${pids[@]}" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    alive=()
    for pid in "${pids[@]}"; do if kill -0 "$pid" 2>/dev/null; then alive+=("$pid"); fi; done
    [ ${#alive[@]} -eq 0 ] && return 0
    sleep 0.5
  done
  kill -9 "${alive[@]}" 2>/dev/null || true
  echo "    force-killed: ${alive[*]}"
}

# Compose's own rule, so an unset name matches the project Compose runs.
normalize_project_name() { # normalize_project_name <name>
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -e 's/[^a-z0-9_-]//g' -e 's/^[-_]*//'
}

# Main's COMPOSE_PROJECT_NAME, else its directory name. Derived rather than
# fixed, so a fork needs no setting and an existing volume keeps its name.
project_prefix() {
  local main name
  main="$(main_checkout)"
  name="$(read_key "$main/$ROOT_ENV" COMPOSE_PROJECT_NAME)"
  normalize_project_name "${name:-$(basename "$main")}"
}

has_slot() { [[ "$(read_key "$ROOT_ENV" WORKTREE_SLOT)" =~ ^[1-9]$ ]]; }

# Anything but `own` counts as shared, so a missing value is the safe one.
has_own_stack() { [ "$(read_key "$SERVER_ENV" WORKTREE_DB)" = own ]; }

# A promoted worktree's .env can be main's again, re-created by setup or copied by
# hand. Compose would then act on main's project, or on a new one if main's name is
# unset. Not derived again: the folder may have been renamed since promotion. Not
# matched against `<prefix>-`: the prefix changes when main's folder is renamed.
require_own_project() {
  has_own_stack || return 0
  local project prefix
  project="$(read_key "$ROOT_ENV" COMPOSE_PROJECT_NAME)"
  prefix="$(project_prefix 2>/dev/null)"
  if [ -n "$project" ] && [ "$project" != "$prefix" ]; then return 0; fi
  echo "FAIL: this worktree has its own database, but COMPOSE_PROJECT_NAME in its .env is"
  echo "'$project', which is not its own project. Set it back to the name it was promoted"
  echo "with, usually $prefix-<folder>: 'docker volume ls' lists it as <name>_postgres-data."
  echo "Then run: make worktree-setup"
  return 1
}

base_port() { # base_port <main checkout> <file> <key> <default>
  local v
  v="$(read_key "$1/$2" "$3")"
  v="${v:-$4}"
  if ! [[ "$v" =~ ^[0-9]+$ ]]; then
    echo "FAIL: $3=$v in $1/$2 is not a port number." >&2
    return 1
  fi
  echo "$v"
}

# Every check runs before the first copy, so a FAIL leaves nothing half-made.
# Staging and production files are never copied: a worktree has no use for them.
copy_env_files() { # copy_env_files <main checkout>
  local main=$1 f
  for f in "$ROOT_ENV" "$SERVER_ENV" "$WEB_ENV"; do
    if [ ! -f "$f" ] && [ ! -f "$main/$f" ]; then
      echo "FAIL: $main/$f does not exist. Set up the main checkout first"
      echo "(the run-stack skill, 'First run'), then re-run this."
      return 1
    fi
  done
  echo "==> Env files"
  for f in "$ROOT_ENV" "$SERVER_ENV" "$WEB_ENV" server/.env.test; do
    # A link to main's file would carry this worktree's ports into main.
    if [ -L "$f" ]; then rm "$f"; fi
    if [ -f "$f" ]; then
      echo "    $f (kept)"
    elif [ -f "$main/$f" ]; then
      # Spelled out: `set -e` is off inside a function called with `||`. A partial
      # file would be kept by every later run.
      if ! cp -p "$main/$f" "$f"; then
        rm -f "$f"
        echo "FAIL: could not copy $main/$f."
        return 1
      fi
      echo "    $f (copied from $main)"
    else
      echo "    $f (absent in the main checkout too; skipped)"
    fi
  done
}

# mkdir is atomic everywhere; macOS has no flock. The lock is never taken over
# automatically: two waiters could both decide it is stale.
lock_slots() {
  SLOT_LOCK="$(git rev-parse --path-format=absolute --git-common-dir)/worktree-slot.lock"
  local tries=$((${WORKTREE_LOCK_TIMEOUT:-30} * 5))
  until mkdir "$SLOT_LOCK" 2>/dev/null; do
    tries=$((tries - 1))
    if [ "$tries" -le 0 ]; then
      echo "FAIL: another worktree setup holds $SLOT_LOCK."
      echo "If none is running, an interrupted one left it: rmdir '$SLOT_LOCK' and re-run."
      return 1
    fi
    sleep 0.2
  done
  trap 'rmdir "$SLOT_LOCK" 2>/dev/null || true' EXIT
}

unlock_slots() {
  rmdir "$SLOT_LOCK"
  trap - EXIT
}

# Sets SLOT, empty when none is free. Claimed once and saved: recomputing it per
# run would move every URL the day something else held a port. Locked, because
# Orca can set up two worktrees at the same time.
claim_slot() { # claim_slot <web base> <api base> <db base>
  local taken=" " path n p busy
  if has_slot; then
    SLOT="$(read_key "$ROOT_ENV" WORKTREE_SLOT)"
    echo "==> Slot $SLOT (already assigned)"
    return 0
  fi
  SLOT=""
  lock_slots || return 1
  while IFS= read -r path; do
    is_here "$path" && continue
    taken+="$(read_key "$path/$ROOT_ENV" WORKTREE_SLOT) "
  done < <(worktrees)
  for n in $(seq 1 "$MAX_SLOT"); do
    case "$taken" in *" $n "*) continue ;; esac
    busy=""
    for p in "$@"; do
      if port_busy $((p + STEP * n)); then busy+=" $((p + STEP * n))"; fi
    done
    if [ -n "$busy" ]; then
      echo "    slot $n skipped: port(s)$busy already in use by something else"
      continue
    fi
    SLOT=$n
    upsert "$ROOT_ENV" WORKTREE_SLOT "$SLOT"
    echo "==> Slot $SLOT (newly assigned)"
    break
  done
  unlock_slots
}

# Frozen: resolving belongs to whoever changes a dependency. Both tools hard-link
# from a global cache, so a second copy is quick and small.
#
# The venv is relocatable: its scripts (alembic, pytest, ruff) find Python beside
# themselves. Orca can rename the worktree's folder after setup, which would
# otherwise leave each with a dead interpreter path that `uv sync` doesn't repair.
install_dependencies() {
  [ -z "${WORKTREE_SKIP_DEPS:-}" ] || return 0 # scripts/worktree/test.sh
  echo "==> Server dependencies (uv sync)"
  (cd server && { [ -d .venv ] || uv venv --relocatable; } && uv sync --frozen)
  echo "==> Web dependencies (pnpm install)"
  (cd web-app && pnpm install --frozen-lockfile)
}

# Everything a linked worktree needs, whichever database it uses. Sets SLOT and
# WEB_PORT, API_PORT, DB_PORT. Idempotent, and recomputed from main's ports each
# time, so a re-run after main moves to another block moves this worktree too.
#
# Values are written into the files, not derived at runtime: set_env.sh sources
# server/.env.development with `set -a`, so its POSTGRES_PORT beats anything
# exported; and ALLOWED_ORIGINS gates Clerk's azp check, so a missing origin
# looks like broken auth.
prepare_worktree() {
  local main web api db offset
  require_main_checkout || return 1
  main="$(main_checkout)"
  copy_env_files "$main" || return 1
  require_own_project || return 1
  web="$(base_port "$main" "$ROOT_ENV" WEB_HOST_PORT 4900)" || return 1
  api="$(base_port "$main" "$ROOT_ENV" API_HOST_PORT 4904)" || return 1
  db="$(base_port "$main" "$SERVER_ENV" POSTGRES_PORT 4906)" || return 1
  claim_slot "$web" "$api" "$db" || return 1
  if [ -z "$SLOT" ] && has_own_stack; then
    echo "FAIL: no free slot between 1 and $MAX_SLOT, and without one this worktree's database"
    echo "would get main's port. Remove a finished worktree ('make worktree-clean', then"
    echo "'git worktree remove') and re-run this."
    return 1
  fi

  offset=$((STEP * ${SLOT:-0}))
  WEB_PORT=$((web + offset))
  API_PORT=$((api + offset))
  if has_own_stack; then
    DB_PORT=$((db + offset))
  else
    DB_PORT=$db
    upsert "$SERVER_ENV" WORKTREE_DB shared
  fi
  upsert "$ROOT_ENV" WEB_HOST_PORT "$WEB_PORT"
  upsert "$ROOT_ENV" API_HOST_PORT "$API_PORT"
  upsert "$SERVER_ENV" POSTGRES_PORT "$DB_PORT"
  upsert "$SERVER_ENV" ALLOWED_ORIGINS "'[\"http://localhost:$WEB_PORT\", \"http://localhost:$API_PORT\"]'"
  upsert "$WEB_ENV" NEXT_PUBLIC_API_URL "http://localhost:$API_PORT"

  install_dependencies
}
