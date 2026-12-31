#!/usr/bin/env bash
# Create a linked worktree under <main>/.claude/worktrees/<name> and make it
# ready: `git worktree add`, then that worktree's own setup.sh, which gives it
# ports and leaves it on the main checkout's database. With promote=1, its
# init.sh instead, which gives it a database of its own.
#
#     new.sh <name> [branch] [promote]      # branch defaults to feat/<name>
#
# Branch: an existing local branch is checked out; else origin/<branch> is
# tracked (a PR branch); else a new branch starts from the current HEAD.
#
# Why not `claude --worktree`: it names the branch worktree-<name>, bases it on
# origin's default branch, starts before setup has run, and on a clean exit
# removes the directory without worktree-clean, stranding its volume and images.
#
# NAME is limited to lowercase letters, digits and '-': it becomes part of the
# compose project name, which should match what was typed.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

NAME="${1:-}"
BRANCH="${2:-}"
PROMOTE="${3:-}"

if [ -z "$NAME" ]; then
  echo "Usage: make worktree-new NAME=<name> [BRANCH=<branch>] [PROMOTE=1 [COPY_DATA=1]]   (branch defaults to feat/<name>)"
  exit 1
fi
if ! [[ "$NAME" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
  echo "FAIL: NAME='$NAME'. Use lowercase letters, digits and '-' (it becomes the compose project name)."
  exit 1
fi
if [ "${COPY_DATA:-}" = 1 ] && [ "$PROMOTE" != 1 ]; then
  echo "FAIL: COPY_DATA=1 copies into the worktree's own database, so it needs PROMOTE=1."
  echo "Without either, the worktree uses main's database directly."
  exit 1
fi
BRANCH="${BRANCH:-feat/$NAME}"
if ! git check-ref-format --branch "$BRANCH" > /dev/null 2>&1; then
  echo "FAIL: BRANCH='$BRANCH' is not a valid branch name."
  exit 1
fi

DIR="$(main_checkout)/.claude/worktrees/$NAME"
if [ -e "$DIR" ]; then
  echo "FAIL: $DIR already exists. Pick another NAME, or remove that worktree first"
  echo "('make worktree-clean' inside it, then 'git worktree remove')."
  exit 1
fi

echo "==> Worktree $DIR"
if git show-ref --verify --quiet "refs/heads/$BRANCH"; then
  echo "    branch $BRANCH (existing local branch)"
  git worktree add "$DIR" "$BRANCH"
elif git show-ref --verify --quiet "refs/remotes/origin/$BRANCH"; then
  echo "    branch $BRANCH (tracking origin/$BRANCH)"
  git worktree add --track -b "$BRANCH" "$DIR" "origin/$BRANCH"
else
  echo "    branch $BRANCH (new, from $(git rev-parse --abbrev-ref HEAD) at $(git rev-parse --short HEAD))"
  git worktree add -b "$BRANCH" "$DIR"
fi

# The worktree's own copy: main's would see the main checkout and refuse.
if [ "$PROMOTE" = 1 ]; then STEP=init; else STEP=setup; fi
if [ ! -x "$DIR/scripts/worktree/$STEP.sh" ]; then
  echo ""
  echo "FAIL: $BRANCH has no scripts/worktree/$STEP.sh; it predates this setup."
  echo "The worktree exists at $DIR but is not ready. Merge main into"
  echo "$BRANCH, then run 'make worktree-$STEP' inside it."
  exit 1
fi
"$DIR/scripts/worktree/$STEP.sh"

cat <<EOF

Start a session in it:
   cd "$DIR" && claude
EOF
