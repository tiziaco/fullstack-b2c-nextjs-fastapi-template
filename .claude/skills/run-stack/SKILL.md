---
name: run-stack
description: Running this checkout's dev stack natively (VS Code Dev tasks, host processes, Postgres in Docker) or fully in Docker Compose — first-run env files, ports and URLs, the ngrok tunnel for Clerk webhooks, and where migrations run on each path. Use when starting, stopping or tunnelling the app, copying env files on a fresh clone, or when the dev servers start but the database schema is behind.
---

# Running the stack

The two paths are mutually exclusive per checkout — root `CLAUDE.md` says why. `make help`
(root) and `make -C server help` list every target. In a linked worktree, read the
`worktrees` skill first: some targets refuse there, and the ports differ.

## First run

Each service has its own env file. Copy the examples and fill in values:

```bash
cp .env.example .env   # required by the root Makefile (APP_ENV, GRAFANA_ADMIN_PASSWORD, ports)
cp server/.env.example server/.env.development
cp web-app/apps/web/.env.example web-app/apps/web/.env.local
```

The Clerk values are scripted: [`docs/setup/clerk.md`](../../../docs/setup/clerk.md). A
checkout made before the 49xx ports follows "Upgrading an existing checkout" in
[`docs/setup/infrastructure.md`](../../../docs/setup/infrastructure.md). A new worktree gets
all of this from `make worktree-setup`.

## URLs

Main's defaults. Each is a variable; a worktree's are printed by `make worktree-setup`.

| Service | URL | Variable |
|---|---|---|
| Web app | http://localhost:4900 | `WEB_HOST_PORT` in `.env` |
| API, Swagger at `/docs` | http://localhost:4904 | `API_HOST_PORT` in `.env` |
| PostgreSQL | localhost:4906 | `POSTGRES_PORT` in `server/.env.development` |
| Grafana | http://localhost:4907 | `GRAFANA_HOST_PORT` in `.env` |
| Prometheus | http://localhost:4908 | `PROMETHEUS_HOST_PORT` in `.env` |
| cAdvisor | http://localhost:4909 | `CADVISOR_HOST_PORT` in `.env` |

## Native dev

```bash
make dev-preflight      # this checkout's web and API ports are free
make dev-db             # start Postgres and migrate it (light worktree: start main's, never migrate it)
make -C server dev      # API, with reload
make dev-web            # web app
make dev-tunnel         # ngrok: https://$NGROK_DOMAIN -> this checkout's API
make dev-kill           # stop this checkout's dev servers and tunnel; others are left running
```

In VS Code, `Dev: All` (⇧⌘B) chains the first four. `Dev: All + Tunnel` adds the tunnel,
for Clerk webhook work.

Use `make dev-web`, not `pnpm dev:web`, which knows nothing of the ports and starts on 3000.
`NGROK_DOMAIN` and `NGROK_AUTHTOKEN` come from the root `.env`, loaded by the Makefile, so
run the target rather than `ngrok`. It passes `--authtoken` explicitly, for the reason in
[`docs/setup/clerk-webhooks.md`](../../../docs/setup/clerk-webhooks.md).

After pulling a branch with a new migration, run `make dev-db` again, or
`make -C server migrate ENV=development`. The root Makefile has no `migrate` target.

## Docker

```bash
make docker-run         # full stack: web, server, db, prometheus, grafana, cadvisor, ngrok
make docker-run-core    # web, server, db
make docker-run-db      # database only; in a light worktree, main's

make docker-build       # build all; docker-build-web and docker-build-api build one
make docker-migrate     # apply migrations on demand; docker-migrate-status shows the revision
make docker-logs        # follow all; docker-logs-core follows the core services
make docker-stop        # stop all services

make clean              # remove containers, VOLUMES and the shared build cache
make rebuild            # clean + full stack; rebuild-core for the core stack
```

Migrations apply automatically on `docker-run*`: a one-shot `migrate` service runs first, and
`server` waits for it. `NEXT_PUBLIC_*` values are inlined at build time, so a changed API port
needs `make docker-build-web`.

`ngrok` (dev only) tunnels `server:8000` for Clerk webhook delivery. Compose publishes no host
port for it, so its inspection dashboard has no fixed URL.
