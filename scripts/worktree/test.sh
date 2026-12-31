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
  cp "$ROOT/server/Makefile" "$REPO/server/"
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
  "volume ls"*) cat "$STUB/volumes" 2>/dev/null ;;
  "ps"*working_dir*) cat "$STUB/working_dirs" 2>/dev/null ;;
esac
exit 0
STUB
  cp "$CASE/bin/docker" "$CASE/bin/docker-compose"
  chmod +x "$CASE/bin/"*
  export PATH="$CASE/bin:$PATH"
  cd "$REPO" || exit 1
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
  python3 -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", 24914)); s.listen(); time.sleep(60)' &
  local pid=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do lsof -ti :24914 -sTCP:LISTEN > /dev/null 2>&1 && break; sleep 0.2; done
  add_worktree a
  run script setup "$WT"
  kill "$pid"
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

# ── new.sh ───────────────────────────────────────────────────────────────────
t_new_light() {
  ok script new "$REPO" feed
  local dir="$REPO/.claude/worktrees/feed"
  eq "$(git -C "$dir" rev-parse --abbrev-ref HEAD)" feat/feed branch
  eq "$(raw "$dir/.env" WORKTREE_SLOT)" 1 slot
  ko script new "$REPO" feed
  ko script new "$REPO" "Bad Name"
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

# ── Runner ───────────────────────────────────────────────────────────────────
if [ $# -gt 0 ]; then CASES="$*"; else CASES="$(declare -F | sed -n 's/^declare -f t_//p')"; fi
passed=0; failed=0
for c in $CASES; do
  # Not in an `if`: that would switch off `set -e` inside the case.
  ( set -e; make_repo "$c"; "t_$c" ) > "$TMP/out" 2>&1
  if [ $? -eq 0 ]; then
    passed=$((passed + 1)); echo "PASS: $c"
  else
    failed=$((failed + 1)); echo "FAIL: $c"; sed 's/^/    /' "$TMP/out" | tail -n 8
  fi
done
echo
echo "SUMMARY: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
