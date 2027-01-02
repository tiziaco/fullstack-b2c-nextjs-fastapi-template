---
name: worktrees
description: Working in a linked git worktree — a light one that uses the main checkout's database on its own web and API ports, or one promoted to its own database and Docker stack. When to promote, copying main's data, port slots, what setup and init write, tearing one down, and merging branches built in parallel. Use when running make worktree-new / worktree-setup / worktree-init / worktree-clean, working inside any linked worktree, before writing or running a migration or upgrading LangGraph or Mem0 in one, when a docker-* or migrate target refuses, when picking up a PR branch to run side by side, or when merging two branches that each added a migration.
---

# Parallel worktrees

Every linked worktree gets its own web and API ports, so it runs beside main. It
is one of two kinds, by whose database it uses. Tests need neither: they start
their own Postgres through testcontainers.

| | Light | Promoted |
|---|---|---|
| Made by | `make worktree-new`, or `make worktree-setup` in an existing worktree | `make worktree-new PROMOTE=1`, or `make worktree-init` in an existing worktree |
| Web and API ports | its own | its own, the same as before promotion |
| Database | main's, with main's data | its own: empty, or a copy with `COPY_DATA=1` |
| Run natively (`Dev: All`) | yes | yes |
| `make docker-run-db`, `make dev-db` | start main's database, never migrate it | start its own; `dev-db` also migrates it |
| Run in Docker (`make docker-run-core`) | refuses | yes |
| Any Alembic command that reaches the database | refuses | runs on its own database |
| `make worktree-clean` | stops its dev servers | also removes its containers, volume and images |

`make docker-run`, `clean` and `rebuild*` refuse in every worktree: monitoring and
ngrok have one copy, and `clean` prunes the build cache all checkouts share.

## When to promote

Run `make worktree-init` in the worktree **before**:

- **writing or running a migration**, or checking out a branch that carries one main
  doesn't have. In a light worktree it would change main's database for every checkout.
- **upgrading LangGraph or Mem0.** The API runs LangGraph's own table setup at startup
  (`server/app/agents/shared/checkpointing/postgres.py`), outside Alembic, so starting
  an upgraded version can change main's tables. Nothing refuses this one.
- running the app in Docker.

Promotion stops this worktree's API if it is running, because it would stay on main's
database. Start it again afterwards.

Everything else stays light. Shared data works both ways: a user or conversation
deleted in a light worktree is deleted in main.

`make worktree-init COPY_DATA=1` also copies main's schema and rows into the new
database, to try a migration on real data. Main's database must be running. It
refuses once the worktree's database has tables; to start over, `make worktree-clean`
first. Without it the database is empty, and users are created again at first sign-in.

## Creating and removing one

```bash
make worktree-new NAME=feed                         # .claude/worktrees/feed on feat/feed, light
make worktree-new NAME=x BRANCH=fix/x               # another branch name
make worktree-new NAME=feed PROMOTE=1 COPY_DATA=1   # its own database, with main's data
cd .claude/worktrees/feed && claude

make dev-db                             # light: starts main's database; promoted: starts and migrates its own
make -C server dev                      # and, in another terminal: make dev-web

make worktree-init                      # inside a light one, before migration work

make worktree-clean                     # inside it, when done
cd ../../.. && git worktree remove .claude/worktrees/feed
```

`worktree-new` checks out an existing local branch, tracks one that exists only as
`origin/<branch>` (how you pick up a PR branch), and otherwise creates it from the
current HEAD. For a worktree some other tool created, run `make worktree-setup` inside
it. Orca does both ends through `orca.yaml`: see `references/orca.md`.

**Don't use `claude --worktree`.** It names the branch `worktree-<name>`, bases it on
`origin/main`, starts before setup has run, and on exit deletes the folder without
`worktree-clean`, stranding a promoted worktree's volume and images.

## Slots

| Slot | Web | API | Postgres | Compose project |
|---|---|---|---|---|
| 0 (main) | base | base | base | `COMPOSE_PROJECT_NAME`, else the directory name |
| N (1–9), light | base + 10N | base + 10N | main's | none |
| N (1–9), promoted | base + 10N | base + 10N | base + 10N | `<main's project>-<worktree dir>` |

Bases are main's `WEB_HOST_PORT` and `API_HOST_PORT` in its root `.env` and its
`POSTGRES_PORT` in `server/.env.development`, defaulting to 4900 / 4904 / 4906. What the
scripts write into the worktree's env files:

| Key | File | Written by |
|---|---|---|
| `WORKTREE_SLOT`, `WEB_HOST_PORT`, `API_HOST_PORT` | `.env` | setup |
| `POSTGRES_PORT`, `ALLOWED_ORIGINS`, `WORKTREE_DB` (`shared` or `own`) | `server/.env.development` | setup, init |
| `NEXT_PUBLIC_API_URL` | `web-app/apps/web/.env.local` | setup |
| `COMPOSE_PROJECT_NAME` | `.env` | init, once |

- **Both scripts are idempotent.** A slot and a project name are kept once assigned, and
  hand edits to other keys survive. `ALLOWED_ORIGINS` is rewritten to the worktree's two
  origins; extra ones main lists are not carried over.
- **No free slot?** Setup still finishes, on main's ports: edit and test there, but don't
  run the app while main does. Remove a finished worktree and re-run setup.
  A promoted worktree fails instead: its database would get main's port.
- **"COMPOSE_PROJECT_NAME in its .env is …"** in a promoted worktree: its `.env` was replaced
  by main's. Put back the name the message describes, then run `make worktree-setup`.
- **Main's ports changed?** Re-run `make worktree-setup` in each worktree.
- **"another worktree setup holds …worktree-slot.lock"** with none running: an interrupted
  setup left it. Remove the folder the message names.
- **"This run would migrate localhost:…"** in a promoted worktree: the shell has another
  checkout's variables, usually from `source scripts/set_env.sh`. Use a new shell.
- **"git can't find the main checkout"**: its folder was moved. Run the printed
  `git worktree repair` in main.
- **Clerk webhooks reach one checkout at a time.** There is one ngrok domain; run
  `make dev-tunnel` in the checkout that needs it. Users don't depend on it: they are
  created on their first authenticated request.
- **Swagger's Authorize button** needs this port registered with Clerk:
  `make clerk-bootstrap-oauth`, once per slot. It writes to the shared Clerk instance.

## Merging parallel branches

- Two branches that each add a migration off the same head leave Alembic with two heads:
  `cd server && uv run alembic merge heads -m "merge <a> and <b>"` after the second
  merge, and commit the result.
- Never hand-merge `server/openapi.json` or the generated client. Take either side, run
  `make gen-contract`, and commit what it produces.

The scripts are in `scripts/worktree/`; `make test-scripts` tests them without Docker.
