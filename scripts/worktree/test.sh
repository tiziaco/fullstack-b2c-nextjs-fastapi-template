#!/usr/bin/env bash
# Tests for scripts/worktree/* and scripts/lib/env.sh. Needs git and lsof; never
# touches this checkout, a real port of the stack, or the Docker daemon.
#
#     test.sh [case ...]      # every case by default
#
# Each case gets its own repository, "<tmp>/<case>/my repo" (the space is on
# purpose), with a copy of this checkout's scripts, dummy env files on the
# 249xx ports, and `docker` / `docker-compose` stubs that log their arguments.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# pwd -P: macOS's temp dir is a symlink, and the scripts compare physical paths.
TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT

# A git hook exports these; they would point every git call at the real repo.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export WORKTREE_SKIP_DEPS=1
# `make test-scripts` exports this checkout's own values.
unset WORKTREE_SLOT WORKTREE_DB COMPOSE_PROJECT_NAME WEB_HOST_PORT API_HOST_PORT POSTGRES_PORT \
  COPY_DATA MAKEFLAGS MAKELEVEL MFLAGS APP_ENV DOCKER_COMPOSE

# ── Helpers ──────────────────────────────────────────────────────────────────
fail() { echo "ASSERT: $*"; exit 1; }
eq() { [ "$1" = "$2" ] || fail "$3: expected '$2', got '$1'"; }
has() { case "$1" in *"$2"*) ;; *) fail "output lacks '$2': $1" ;; esac; }
lacks() { case "$1" in *"$2"*) fail "output has '$2': $1" ;; esac; }

# Run a command; its exit code lands in RC and its output in OUT.
run() { RC=0; OUT="$("$@" 2>&1)" || RC=$?; }
ok() { run "$@"; [ "$RC" = 0 ] || fail "'$*' exited $RC: $OUT"; }
ko() { run "$@"; [ "$RC" != 0 ] || fail "'$*' succeeded: $OUT"; }

# The raw value, quotes included.
raw() { sed -n "s/^$2=//p" "$1" | tail -n 1; }

make_repo() {
  CASE="$TMP/$1"
  REPO="$CASE/my repo"
  mkdir -p "$REPO/server" "$REPO/web-app/apps/web" "$CASE/bin"
  cp -R "$ROOT/scripts" "$ROOT/Makefile" "$ROOT/docker-compose.dev.yml" "$REPO/"
  cp -R "$ROOT/server/Makefile" "$ROOT/server/scripts" "$REPO/server/"
  printf '.env\n.env.*\n' > "$REPO/.gitignore"
  touch "$REPO/web-app/apps/web/.keep"
  git -C "$REPO" init -q -b main
  git -C "$REPO" add -A
  git -C "$REPO" commit -qm init
  printf 'APP_ENV=development\nWEB_HOST_PORT=24900\nAPI_HOST_PORT=24904\n' > "$REPO/.env"
  printf 'POSTGRES_PORT=24906\nALLOWED_ORIGINS='\''["http://localhost:24900"]'\''\n' > "$REPO/server/.env.development"
  printf 'NEXT_PUBLIC_API_URL=http://localhost:24904\n' > "$REPO/web-app/apps/web/.env.local"

  export DOCKER_LOG="$CASE/docker.log" STUB="$CASE/stub"
  : > "$DOCKER_LOG"
  mkdir -p "$STUB"
  # Answers come from files in $STUB, so a case sets up Docker's state by writing them.
  cat > "$CASE/bin/docker" <<'STUB'
#!/usr/bin/env bash
echo "docker $*" >> "$DOCKER_LOG"
case "$*" in
  info) [ ! -e "$STUB/docker_down" ] || exit 1 ;;
  "volume ls"*) cat "$STUB/volumes" 2>/dev/null ;;
  "ps"*working_dir*) cat "$STUB/working_dirs" 2>/dev/null ;;
  "ps"*project=myrepo\ *service=db*) cat "$STUB/main_db" 2>/dev/null ;;
  "ps"*project=myrepo-a\ *service=db*) echo wt-db ;;
  "exec"*information_schema*) cat "$STUB/table_count" 2>/dev/null || echo 0 ;;
  "exec"*pg_dump*) echo "-- partial or whole dump"; exit "$(cat "$STUB/dump_rc" 2>/dev/null || echo 0)" ;;
  "exec"*psql*) cat > "$STUB/restored" ;;
esac
exit 0
STUB
  # Compose also records what decides whose stack it acts on.
  { cat "$CASE/bin/docker" | sed '$d'
    echo 'echo "$PWD|${COMPOSE_PROJECT_NAME:-}|${POSTGRES_PORT:-}|${APP_ENV:-}" >> "$STUB/compose_context"'
  } > "$CASE/bin/docker-compose"
  chmod +x "$CASE/bin/"*
  export PATH="$CASE/bin:$PATH"
  cd "$REPO" || exit 1
}

use_ports() { # use_ports <block>: main's ports become <block>00, 04 and 06
  printf 'WEB_HOST_PORT=%s00\nAPI_HOST_PORT=%s04\n' "$1" "$1" > "$REPO/.env"
  echo "POSTGRES_PORT=$1""06" > "$REPO/server/.env.development"
}

listen() { # listen <port> [dir]: a process listening there; sets LISTENER
  ( cd "${2:-/}" && exec python3 -c 'import socket,sys,time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(); time.sleep(30)' "$1" ) > /dev/null 2>&1 &
  LISTENER=$!
  local i
  for i in $(seq 1 50); do
    lsof -ti ":$1" -sTCP:LISTEN > /dev/null 2>&1 && return 0
    sleep 0.1
  done
  fail "nothing listens on $1"
}

add_worktree() { git -C "$REPO" worktree add -q -b "wt-$1" "$CASE/work trees/$1"; WT="$CASE/work trees/$1"; }
script() { local s=$1 wt=$2; shift 2; "$wt/scripts/worktree/$s.sh" "$@"; }

# ── setup.sh ─────────────────────────────────────────────────────────────────
t_setup_light() {
  add_worktree a
  ok script setup "$WT"
  eq "$(raw "$WT/.env" WORKTREE_SLOT)" 1 slot
  eq "$(raw "$WT/.env" WEB_HOST_PORT)" 24910 web
  eq "$(raw "$WT/.env" API_HOST_PORT)" 24914 api
  eq "$(raw "$WT/server/.env.development" POSTGRES_PORT)" 24906 "main's postgres"
  eq "$(raw "$WT/server/.env.development" WORKTREE_DB)" shared db
  eq "$(raw "$WT/server/.env.development" ALLOWED_ORIGINS)" \
    "'[\"http://localhost:24910\", \"http://localhost:24914\"]'" origins
  eq "$(raw "$WT/web-app/apps/web/.env.local" NEXT_PUBLIC_API_URL)" http://localhost:24914 "api url"
  eq "$(raw "$REPO/.env" WEB_HOST_PORT)" 24900 "main's web port untouched"
  eq "$(raw "$REPO/.env" WORKTREE_SLOT)" "" "main has no slot"
}

t_setup_twice() {
  add_worktree a
  ok script setup "$WT"
  echo FOO=bar >> "$WT/.env"
  ok script setup "$WT"
  eq "$(raw "$WT/.env" WORKTREE_SLOT)" 1 slot
  eq "$(raw "$WT/.env" FOO)" bar "hand edit"
}

t_setup_concurrent() {
  add_worktree a; local a=$WT
  add_worktree b; local b=$WT
  add_worktree c; local c=$WT
  script setup "$a" & script setup "$b" & script setup "$c" &
  wait
  eq "$(for w in "$a" "$b" "$c"; do raw "$w/.env" WORKTREE_SLOT; done | sort | tr '\n' ' ')" "1 2 3 " slots
  [ ! -e "$REPO/.git/worktree-slot.lock" ] || fail "lock left behind"
}

t_setup_follows_main() {
  add_worktree a
  ok script setup "$WT"
  printf 'WEB_HOST_PORT=25900\nAPI_HOST_PORT=25904\n' > "$REPO/.env"
  echo POSTGRES_PORT=25906 > "$REPO/server/.env.development"
  ok script setup "$WT"
  eq "$(raw "$WT/.env" WORKTREE_SLOT)" 1 slot
  eq "$(raw "$WT/.env" WEB_HOST_PORT)" 25910 web
  eq "$(raw "$WT/server/.env.development" POSTGRES_PORT)" 25906 "main's postgres"
}

t_setup_skips_busy_port() {
  use_ports 251
  listen 25114
  add_worktree a
  run script setup "$WT"
  kill "$LISTENER"
  eq "$RC" 0 "exit code"
  eq "$(raw "$WT/.env" WORKTREE_SLOT)" 2 slot
}

fill_slots() { # nine worktrees that hold every slot
  local n
  for n in 1 2 3 4 5 6 7 8 9; do
    add_worktree "full$n"
    echo "WORKTREE_SLOT=$n" > "$WT/.env"
  done
}

t_setup_no_slot_left() {
  fill_slots
  add_worktree tenth
  ok script setup "$WT"
  has "$OUT" "no free slot"
  eq "$(raw "$WT/.env" WORKTREE_SLOT)" "" slot
  eq "$(raw "$WT/.env" WEB_HOST_PORT)" 24900 "main's web port"
}

t_setup_stale_lock() {
  add_worktree a
  mkdir "$REPO/.git/worktree-slot.lock"
  export WORKTREE_LOCK_TIMEOUT=1
  ko script setup "$WT"
  has "$OUT" "$REPO/.git/worktree-slot.lock"
  [ -d "$REPO/.git/worktree-slot.lock" ] || fail "someone else's lock was removed"
}

t_setup_no_main_env() {
  rm "$REPO/server/.env.development"
  add_worktree a
  ko script setup "$WT"
  has "$OUT" "server/.env.development"
  [ ! -e "$WT/.env" ] || fail ".env was created"
}

t_setup_in_main() { ko script setup "$REPO"; has "$OUT" "main checkout"; }

# A symlinked env file would send the slot's values into main's.
t_setup_symlinked_env() {
  add_worktree a
  ln -s "$REPO/.env" "$WT/.env"
  ok script setup "$WT"
  eq "$(raw "$REPO/.env" WORKTREE_SLOT)" "" "main has no slot"
  eq "$(raw "$WT/.env" WORKTREE_SLOT)" 1 slot
}

# A half-made file would be "kept" by every later run.
t_setup_copy_fails() {
  add_worktree a
  chmod 000 "$REPO/web-app/apps/web/.env.local"
  ko script setup "$WT"
  has "$OUT" "FAIL: "
  [ ! -e "$WT/web-app/apps/web/.env.local" ] || fail "a partial file was left"
}

t_setup_commented_ports() {
  printf 'WEB_HOST_PORT=24900 # web\nAPI_HOST_PORT="24904" # api\n' > "$REPO/.env"
  echo 'POSTGRES_PORT=24906   # host port' > "$REPO/server/.env.development"
  add_worktree a
  ok script setup "$WT"
  eq "$(raw "$WT/.env" WEB_HOST_PORT)" 24910 web
  eq "$(raw "$WT/.env" API_HOST_PORT)" 24914 api
}

# ── init.sh ──────────────────────────────────────────────────────────────────
t_init_promotes() {
  add_worktree a
  ok script setup "$WT"
  ok script init "$WT"
  eq "$(raw "$WT/.env" WORKTREE_SLOT)" 1 slot
  eq "$(raw "$WT/.env" WEB_HOST_PORT)" 24910 web
  eq "$(raw "$WT/.env" COMPOSE_PROJECT_NAME)" myrepo-a project
  eq "$(raw "$WT/server/.env.development" POSTGRES_PORT)" 24916 postgres
  eq "$(raw "$WT/server/.env.development" WORKTREE_DB)" own db
  # A later setup, which Orca or a person may run, must not demote it.
  ok script setup "$WT"
  eq "$(raw "$WT/server/.env.development" POSTGRES_PORT)" 24916 "postgres after setup"
  eq "$(raw "$WT/server/.env.development" WORKTREE_DB)" own "db after setup"
}

# A running API holds main's port in its environment, and --reload keeps it.
t_init_stops_api() {
  use_ports 256
  add_worktree a
  ok script setup "$WT"
  listen 25610 "$WT/web-app"; local web=$LISTENER
  listen 25614 "$WT/server"; local api=$LISTENER
  ok script init "$WT"
  ! kill -0 "$api" 2>/dev/null || fail "the API still runs on main's database"
  kill -0 "$web" 2>/dev/null || fail "the web server was stopped"
  kill "$web"
  has "$OUT" "Start the API again"
}

t_init_after_rename() {
  add_worktree a
  ok script init "$WT"
  git -C "$REPO" worktree move "$WT" "$CASE/work trees/b"
  ok script init "$CASE/work trees/b"
  eq "$(raw "$CASE/work trees/b/.env" COMPOSE_PROJECT_NAME)" myrepo-a project
}

t_init_name_taken() {
  add_worktree a
  echo myrepo-a_postgres-data > "$STUB/volumes"
  ko script init "$WT"
  has "$OUT" myrepo-a_postgres-data
  eq "$(raw "$WT/server/.env.development" WORKTREE_DB)" shared db
}

# Unchecked, the name could be another project's, whose volume clean would delete.
t_init_docker_down() {
  add_worktree a
  touch "$STUB/docker_down"
  ko script init "$WT"
  has "$OUT" "Docker is unreachable"
  eq "$(raw "$WT/server/.env.development" WORKTREE_DB)" shared db
  eq "$(raw "$WT/.env" COMPOSE_PROJECT_NAME)" "" project
  rm "$STUB/docker_down"
  ok script init "$WT"
}

t_init_name_used_by_worktree() {
  add_worktree a
  ok script init "$WT"
  git -C "$REPO" worktree move "$WT" "$CASE/work trees/moved"
  git -C "$REPO" worktree add -q -b other "$CASE/work trees/a"
  ko script init "$CASE/work trees/a"
  has "$OUT" "$CASE/work trees/moved"
}

t_init_no_slot_left() {
  fill_slots
  add_worktree tenth
  ko script init "$WT"
  has "$OUT" "no free slot"
  eq "$(raw "$WT/server/.env.development" WORKTREE_DB)" shared db
}

# A promoted worktree that lost its .env gets main's copy, and main's project in it.
t_promoted_lost_env() {
  add_worktree a
  ok script init "$WT"
  local name
  for name in "" main-stack; do
    printf 'WEB_HOST_PORT=24900\nCOMPOSE_PROJECT_NAME=%s\n' "$name" > "$REPO/.env"
    rm "$WT/.env"
    ko script setup "$WT"
    has "$OUT" "COMPOSE_PROJECT_NAME"
    ko script init "$WT"
    has "$OUT" "COMPOSE_PROJECT_NAME"
  done
  sed 's/^COMPOSE_PROJECT_NAME=.*/COMPOSE_PROJECT_NAME=myrepo-a/' "$WT/.env" > "$WT/.env.new"
  mv "$WT/.env.new" "$WT/.env"
  ok script setup "$WT"
  eq "$(raw "$WT/server/.env.development" POSTGRES_PORT)" 24916 postgres
}

# Copied by hand, so neither setup nor init runs before the Docker targets do.
t_promoted_copied_env() {
  add_worktree a
  ok script init "$WT"
  echo COMPOSE_PROJECT_NAME=main-stack >> "$REPO/.env"
  cp "$REPO/.env" "$WT/.env"
  : > "$DOCKER_LOG"
  local target
  for target in docker-run-db dev-db docker-run-core docker-stop docker-migrate; do
    ko make -C "$WT" "$target"
    has "$OUT" "COMPOSE_PROJECT_NAME"
  done
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
}

# Without a slot, its database port would be main's.
t_promoted_no_slot_left() {
  add_worktree a; local a=$WT
  ok script init "$a"
  sed '/^WORKTREE_SLOT=/d' "$a/.env" > "$a/.env.new"
  mv "$a/.env.new" "$a/.env"
  fill_slots
  ko script setup "$a"
  has "$OUT" "no free slot"
  eq "$(raw "$a/server/.env.development" POSTGRES_PORT)" 24916 postgres
}

t_init_in_main() { ko script init "$REPO"; has "$OUT" "main checkout"; }

t_new_promoted() {
  ok script new "$REPO" feed "" 1
  eq "$(raw "$REPO/.claude/worktrees/feed/.env" COMPOSE_PROJECT_NAME)" myrepo-feed project
}

# ── copy_data.sh, through init.sh ───────────────────────────────────────────
promoted_copy() { # a worktree promoted with COPY_DATA=1, main's database running
  echo main-db > "$STUB/main_db"
  add_worktree a
  export COPY_DATA=1
}

t_copy_runs() {
  promoted_copy
  ok script init "$WT"
  local log; log="$(cat "$DOCKER_LOG")"
  has "$log" "exec main-db sh -c pg_dump"
  has "$log" "exec -i wt-db sh -c psql"
  has "$log" "--single-transaction"
  has "$log" "ON_ERROR_STOP=1"
  has "$log" "up -d --wait db"
  has "$(cat "$STUB/restored")" "whole dump"
}

t_copy_needs_main_db() {
  promoted_copy
  rm "$STUB/main_db"
  ko script init "$WT"
  has "$OUT" "$REPO"
  has "$OUT" "make docker-run-db"
  eq "$(raw "$WT/server/.env.development" WORKTREE_DB)" own "still promoted"
  lacks "$(cat "$DOCKER_LOG")" pg_dump
}

t_copy_refuses_non_empty() {
  promoted_copy
  echo 3 > "$STUB/table_count"
  ko script init "$WT"
  has "$OUT" "3 tables"
  lacks "$(cat "$DOCKER_LOG")" pg_dump
}

# A dump that dies midway must never reach psql, which would commit what it got.
t_copy_dump_fails() {
  promoted_copy
  echo 1 > "$STUB/dump_rc"
  ko script init "$WT"
  [ ! -e "$STUB/restored" ] || fail "a partial dump was restored"
}

t_init_without_copy() {
  echo main-db > "$STUB/main_db"
  add_worktree a
  ok script init "$WT"
  lacks "$(cat "$DOCKER_LOG")" pg_dump
}

t_new_copy_needs_promote() {
  export COPY_DATA=1
  ko script new "$REPO" feed
  has "$OUT" "PROMOTE=1"
  [ ! -e "$REPO/.claude/worktrees/feed" ] || fail "the worktree was created"
}

# ── require.sh, and the Make targets it guards ──────────────────────────────
t_require_matrix() {
  ok script require "$REPO" main x
  ok script require "$REPO" stack x
  add_worktree a
  ko script require "$WT" stack "before setup"
  ok script setup "$WT"
  ko script require "$WT" main x
  ko script require "$WT" stack x
  has "$OUT" "make worktree-init"
  ok script init "$WT"
  ko script require "$WT" main x
  ok script require "$WT" stack x
}

t_make_guards_light() {
  add_worktree a
  ok script setup "$WT"
  local t
  for t in docker-run docker-run-core docker-stop docker-build docker-build-web \
    docker-build-api docker-migrate docker-migrate-status clean rebuild rebuild-core; do
    ko make -C "$WT" "$t"
    has "$OUT" "FAIL: "
  done
  for t in docker-run docker-stop docker-stop-server; do
    ko make -C "$WT/server" "$t" ENV=development
    has "$OUT" "FAIL: "
  done
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
}

t_make_guards_promoted() {
  add_worktree a
  ok script init "$WT"
  : > "$DOCKER_LOG"
  local t
  for t in docker-run clean rebuild rebuild-core; do ko make -C "$WT" "$t"; done
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
  ok make -C "$WT" docker-run-core NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY=x
  has "$(cat "$DOCKER_LOG")" "up -d web server db"
}

# Main's folder was moved, so git can't resolve the worktree. It must not pass for main.
t_guards_after_main_moved() {
  add_worktree a
  ok script setup "$WT"
  mv "$REPO" "$CASE/moved repo"
  local t
  for t in clean docker-stop docker-run-db; do
    ko make -C "$WT" "$t"
    has "$OUT" "FAIL: "
  done
  ko make -C "$WT" worktree-init
  has "$OUT" "git worktree repair"
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
}

# A downloaded copy has no .git at all, and is nobody's worktree.
t_guards_without_git() {
  rm -rf "$REPO/.git"
  ok script require "$REPO" main x
}

t_server_stop_script_light() {
  add_worktree a
  ok script setup "$WT"
  ko "$WT/server/scripts/stop-docker.sh" development
  has "$OUT" "FAIL: "
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
}

# ── dev-kill ─────────────────────────────────────────────────────────────────
# The worktree sits inside main's folder, as worktree-new makes it.
t_dev_kill_own_only() {
  use_ports 255
  ok script new "$REPO" a
  local wt="$REPO/.claude/worktrees/a"
  listen 25510 "$wt/web-app"; local mine=$LISTENER
  listen 25514 "$REPO/server"; local mains=$LISTENER
  ok make -C "$wt" dev-kill
  ! kill -0 "$mine" 2>/dev/null || fail "the worktree's server is still up"
  kill -0 "$mains" 2>/dev/null || fail "main's server was killed"
  kill "$mains"

  listen 25500 "$wt/web-app"; local worktrees=$LISTENER
  listen 25504 "$REPO/server"; mains=$LISTENER
  ok make -C "$REPO" dev-kill
  ! kill -0 "$mains" 2>/dev/null || fail "main's server is still up"
  kill -0 "$worktrees" 2>/dev/null || fail "main killed the worktree's server"
  kill "$worktrees"
}

# ── run_db.sh: the checkout decides which database starts ───────────────────
t_run_db_main() {
  ok make -C "$REPO" docker-run-db
  ok make -C "$REPO/server" docker-run-db ENV=development
  eq "$(cat "$STUB/compose_context")" "$REPO||24906|development
$REPO||24906|development" "whose stack"
  has "$(cat "$DOCKER_LOG")" "-f docker-compose.dev.yml --env-file server/.env.development up -d --wait db"
}

# Nothing of the worktree's own may reach main's stack.
t_run_db_light() {
  add_worktree a
  ok script setup "$WT"
  echo COMPOSE_PROJECT_NAME=stray >> "$WT/.env"
  ok make -C "$WT" docker-run-db
  ok make -C "$WT/server" docker-run-db
  eq "$(cat "$STUB/compose_context")" "$REPO||24906|development
$REPO||24906|development" "whose stack"
}

t_run_db_promoted() {
  add_worktree a
  ok script init "$WT"
  ok make -C "$WT" docker-run-db
  eq "$(cat "$STUB/compose_context")" "$WT|myrepo-a|24916|development" "whose stack"
}

t_run_db_other_env() {
  cp "$REPO/server/.env.development" "$REPO/server/.env.staging"
  ko make -C "$REPO" docker-run-db ENV=staging
  has "$OUT" "make deploy-check"
  ko make -C "$REPO/server" docker-run-db ENV=production
  has "$OUT" "make deploy-check"
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
}

# ── dev_db.sh ────────────────────────────────────────────────────────────────
stub_uv() {
  printf '#!/usr/bin/env bash\necho "uv $*" >> "$DOCKER_LOG"\n' > "$CASE/bin/uv"
  chmod +x "$CASE/bin/uv"
}

# It starts main's database, and must never migrate it.
t_dev_db_light() {
  stub_uv
  add_worktree a
  ok script setup "$WT"
  ok make -C "$WT" dev-db
  eq "$(cat "$STUB/compose_context")" "$REPO||24906|development" "whose stack"
  lacks "$(cat "$DOCKER_LOG")" "uv "
}

t_dev_db_light_stale_port() {
  add_worktree a
  ok script setup "$WT"
  echo POSTGRES_PORT=25906 > "$REPO/server/.env.development"
  ko make -C "$WT" dev-db
  has "$OUT" "make worktree-setup"
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
}

t_dev_db_before_setup() {
  add_worktree a
  ko make -C "$WT" dev-db
  has "$OUT" "make worktree-setup"
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
}

# `uv` is a stub: whether the migration works is Alembic's business.
t_dev_db_promoted() {
  stub_uv
  add_worktree a
  ok script init "$WT"
  : > "$DOCKER_LOG"
  ok make -C "$WT" dev-db
  has "$(cat "$DOCKER_LOG")" "up -d --wait db"
  has "$(tail -n 1 "$DOCKER_LOG")" "uv run alembic upgrade head"
}

# ── clean.sh ─────────────────────────────────────────────────────────────────
t_clean_in_main() {
  ko make -C "$REPO" worktree-clean
  has "$OUT" "main checkout"
  eq "$(cat "$DOCKER_LOG")" "" "docker calls"
}

t_clean_light() {
  add_worktree a
  ok script setup "$WT"
  ok make -C "$WT" worktree-clean
  lacks "$(cat "$DOCKER_LOG")" " down"
}

# Orca runs it on every delete, also when setup never ran.
t_clean_without_setup() {
  add_worktree a
  ok make -C "$WT" worktree-clean
  lacks "$(cat "$DOCKER_LOG")" " down"
}

t_clean_promoted() {
  add_worktree a
  ok script init "$WT"
  echo "$WT" > "$STUB/working_dirs"
  ok make -C "$WT" worktree-clean
  has "$(cat "$DOCKER_LOG")" "-p myrepo-a -f docker-compose.dev.yml down -v"
  has "$(cat "$DOCKER_LOG")" "image rm myrepo-a-server"
  has "$(cat "$DOCKER_LOG")" "image rm myrepo-a-web"
}

t_clean_after_rename() {
  add_worktree a
  ok script init "$WT"
  echo "$WT" > "$STUB/working_dirs"
  git -C "$REPO" worktree move "$WT" "$CASE/work trees/b"
  ok make -C "$CASE/work trees/b" worktree-clean
  has "$(cat "$DOCKER_LOG")" "-p myrepo-a -f docker-compose.dev.yml down -v"
}

# Orca renamed this worktree, and a new one took its old folder.
t_clean_old_path_reused() {
  add_worktree a
  ok script init "$WT"
  echo "$WT" > "$STUB/working_dirs"
  git -C "$REPO" worktree move "$WT" "$CASE/work trees/b"
  git -C "$REPO" worktree add -q -b again "$CASE/work trees/a"
  ok script setup "$CASE/work trees/a"
  ok make -C "$CASE/work trees/b" worktree-clean
  has "$(cat "$DOCKER_LOG")" "-p myrepo-a -f docker-compose.dev.yml down -v"
}

t_clean_foreign() {
  add_worktree a
  ok script init "$WT"
  mkdir "$CASE/other project"
  echo "$CASE/other project" > "$STUB/working_dirs"
  ko make -C "$WT" worktree-clean
  has "$OUT" "$CASE/other project"
  lacks "$(cat "$DOCKER_LOG")" " down"
}

# An edited env file that names main's project must not take main's volume.
t_clean_names_main() {
  add_worktree a
  ok script init "$WT"
  sed 's/^COMPOSE_PROJECT_NAME=.*/COMPOSE_PROJECT_NAME=myrepo/' "$WT/.env" > "$WT/.env.new"
  mv "$WT/.env.new" "$WT/.env"
  ko make -C "$WT" worktree-clean
  lacks "$(cat "$DOCKER_LOG")" " down"
}

t_clean_processes() {
  use_ports 252
  add_worktree a
  ok script setup "$WT"
  listen 25210 "$WT/web-app"; local mine=$LISTENER
  listen 25214 "$CASE"; local other=$LISTENER
  ok make -C "$WT" worktree-clean
  local alive=0; kill -0 "$other" 2>/dev/null || alive=1
  ! lsof -ti :25210 -sTCP:LISTEN > /dev/null 2>&1 || fail "the worktree's server is still up"
  kill "$other" 2>/dev/null || true
  eq "$alive" 0 "the other process"
}

# ── new.sh ───────────────────────────────────────────────────────────────────
t_new_light() {
  ok script new "$REPO" feed
  local dir="$REPO/.claude/worktrees/feed"
  eq "$(git -C "$dir" rev-parse --abbrev-ref HEAD)" feat/feed branch
  eq "$(raw "$dir/.env" WORKTREE_SLOT)" 1 slot
  ko script new "$REPO" feed
  ko script new "$REPO" "Bad Name"
}

t_new_promote_zero() {
  ok script new "$REPO" feed "" 0
  eq "$(raw "$REPO/.claude/worktrees/feed/server/.env.development" WORKTREE_DB)" shared db
  has "$OUT" "cd \"$REPO/.claude/worktrees/feed\""
}

# ── env.sh ───────────────────────────────────────────────────────────────────
t_upsert_edges() {
  # shellcheck source=../lib/env.sh
  source "$ROOT/scripts/lib/env.sh"
  local f="$CASE/env"
  printf '# note\nexport KEY=old\nLAST=1' > "$f"
  chmod 600 "$f"
  upsert "$f" KEY new
  upsert "$f" ADDED 2
  eq "$(cat "$f")" "$(printf '# note\nKEY=new\nLAST=1\nADDED=2')" content
  eq "$(ls -l "$f" | cut -c1-10)" "-rw-------" mode
  eq "$(read_key "$f" ABSENT)" "" "absent key"
}

t_read_key_like_bash() {
  # shellcheck source=../lib/env.sh
  source "$ROOT/scripts/lib/env.sh"
  local f="$CASE/env" k
  cat > "$f" <<'ENV'
PLAIN=a#b
HASH=#x
SPACED= # nothing
COMMENT=4906 # host port
DOUBLE="x # y" # note
SINGLE='["http://h"]'
export EXPORTED=e
EMPTY=
ENV
  for k in PLAIN HASH SPACED COMMENT DOUBLE SINGLE EXPORTED EMPTY; do
    eq "$(read_key "$f" "$k")" "$(set +u; source "$f"; echo "${!k}")" "$k"
  done
}

# ── Runner ───────────────────────────────────────────────────────────────────
if [ $# -gt 0 ]; then CASES="$*"; else CASES="$(declare -F | sed -n 's/^declare -f t_//p')"; fi
# Cases share nothing, so JOBS of them run at a time. One that opens a listener
# calls use_ports first: on the common 249xx ports it would make another case
# skip a slot.
JOBS=8
run_case() {
  # Not in an `if`: that would switch off `set -e` inside the case.
  ( set -e; make_repo "$1"; "t_$1" ) > "$TMP/$1.out" 2>&1
  echo $? > "$TMP/$1.rc"
}
# A rolling pool through named-pipe tokens: bash 3.2 has no `wait -n`, and fixed
# batches would each wait for their slowest case.
mkfifo "$TMP/pool" && exec 9<> "$TMP/pool" && rm "$TMP/pool"
for _ in $(seq 1 "$JOBS"); do echo >&9; done
for c in $CASES; do
  read -r -u 9 _
  { run_case "$c"; echo >&9; } &
done
wait

passed=0; failed=0
for c in $CASES; do
  if [ "$(cat "$TMP/$c.rc")" = 0 ]; then
    passed=$((passed + 1)); echo "PASS: $c"
  else
    failed=$((failed + 1)); echo "FAIL: $c"; sed 's/^/    /' "$TMP/$c.out" | tail -n 8
  fi
done
echo
echo "SUMMARY: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
