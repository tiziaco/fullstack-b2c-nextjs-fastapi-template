# Template App — Monorepo Guide

Template for a B2C application: one Next.js frontend backed by a single FastAPI server.
Auth and the platform role both come from Clerk — the role is a custom `role` claim on
the session token, sourced from `publicMetadata.role`, not from Clerk Organizations
(there are none).

The template ships **no example domain.** `GET /api/v1/admin/ping` is the worked
example of the role guard — see `server/app/api/v1/admin.py`. Replace or extend it with
real endpoints.

**Two platform roles:** `user` and `admin` (`server/app/models/enums.py`,
`web-app/packages/auth/src/permissions.ts`).

---

## Repo Structure

```
app/
├── server/               # FastAPI backend (Python 3.13, uv)
├── web-app/              # Next.js monorepo (pnpm workspaces)
│   ├── apps/
│   │   └── web/                # The application (port 4900 in main)
│   └── packages/
│       ├── api-client/        # @app/api-client — generated API client from the OpenAPI spec
│       ├── auth/              # @app/auth — AuthProvider, useAppAuth(), Role enum, getUserRole()
│       ├── core/              # @app/core — cn(), NavItem, copy; no renderer, no DOM
│       ├── ui/                # @app/ui — shadcn/Base UI primitives (web only)
│       └── components/        # @app/components — composed app chrome, built on @app/ui
├── infra/                # Infrastructure config
│   ├── prometheus/            # Prometheus scrape config
│   └── grafana/               # Grafana datasources and dashboards
├── docker-compose.dev.yml     # Development stack
└── docker-compose.prod.yml
```

See `server/CLAUDE.md` and `web-app/CLAUDE.md` for service-specific conventions.

Read a feature's doc in `docs/product/features/` before designing a change to it. Planned work
is in `docs/ROADMAP.md`, known bugs in `docs/BUGS.md`, deferred decisions in `docs/TODO.md`.

---

## Running the Stack

There are two ways to run this app, and **they are mutually exclusive**:

- **Docker path** — everything in Compose (`make docker-run`). Includes ngrok.
- **Native path** — app processes on the host, Postgres still in Docker
  (VS Code's `Dev: *` tasks). Needs its own host-side tunnel.

They collide on two resources: the web and API host ports (**4900 and 4904** in the
main checkout), which the compose services publish; and the single static
**`NGROK_DOMAIN`**, claimed by both the `ngrok` compose service and `make dev-tunnel`.
Stop one path before starting the other — `make dev-preflight` checks the ports and
fails with a pointer rather than letting the servers die on a bind error.

The commands for each path — first-run env files, URLs, the VS Code `Dev: *` tasks, the
ngrok tunnel, and where migrations run — are in the `/run-stack` skill. `make help`
lists every root target.

### Parallel worktrees

A linked git worktree runs beside the main checkout on its own web and API ports. It
uses main's database until `make worktree-init` gives it its own. Slots, setup and
teardown are in the `/worktrees` skill; these hold regardless:

- **Create with `make worktree-new`, never `claude --worktree`**, and run
  `make worktree-clean` before removing one. Orca does both through `orca.yaml`.
- **Run `make worktree-init` before writing or running a migration, or upgrading
  LangGraph or Mem0.** Until then both would act on main's database.
- **Never hand-merge `server/openapi.json` or the generated client** — take either
  side, run `make gen-contract`, and commit what it produces.

---

## Deploying

`docker-compose.prod.yml` is the deploy file, and it serves **both** staging
and production — the environment is `APP_ENV`, not a second file. It publishes
no ports: a reverse proxy is the only ingress, and on a Dokploy host that proxy
is Traefik, discovering the containers through the labels in the file.

```bash
make deploy-check                     # staging (default)
make deploy-check DEPLOY_ENV=production
```

It runs under its own compose project, so a running dev stack is untouched, and
it tears itself down afterwards. It needs `server/.env.<env>` (gitignored, never
committed) and, once per machine, `docker network create dokploy-network` — the
deploy file declares that network `external` because a Dokploy host provides it.

**What it proves:** the file parses under `APP_ENV`; the web image builds with its
own `APP_NAME`; a failed migration fails the stack instead of starting the server
against a stale schema; the server reaches healthy with no ingress but its own
healthcheck; nothing publishes a host port.

**What it does not prove: the Traefik labels.** Nothing routes a request through
a proxy. A wrong container port, a router pointing at a service that isn't
declared, a missing `dokploy-network` — each surfaces on the first real deploy,
not here. Reviewing them is the substitute; see
[`docs/setup/deploy-dokploy.md`](docs/setup/deploy-dokploy.md) for the review
checklist and the Dokploy-specific facts behind it.

Also unproven, and worth knowing before a first deploy: `ALLOWED_ORIGINS`
(`server/app/core/config.py:217`) gates **both** CORS and the Clerk `azp`
token-party check (`server/app/utils/auth.py:72`). The browser calls the API
cross-origin — there is no server-side proxy hop — so the web app's origin must
be listed for the deploying environment. A missing entry does not look like a
config error; it looks like broken auth.

Also worth knowing: `NEXT_PUBLIC_*` values are inlined into the web image at
build time, and Compose resolves `build.args` from the invoking shell's
environment, never from the service's own `env_file:` — the Makefile's
`-include` exports only `web-app/apps/web/.env.local`. With one app this is not
yet a trap, but it is the mechanism a second app would need to know about: a
`build.args` value is always whatever the invoking shell happened to export,
not whatever `env_file:` the service declares.

---

## Environment Setup

Each service has its own env file; `/run-stack` has the copy commands for a fresh clone.

Required secrets: Clerk API keys, database credentials, OpenAI key, Langfuse key.

The Clerk values are scripted rather than copied by hand — `make clerk-bootstrap-env`
creates the application and fills them into all three files (creating any that are still
missing), then `make clerk-apply-config` and `make clerk-seed-users` configure the instance
and create two dev users. `make clerk-bootstrap-oauth` is optional and registers the public
PKCE client behind Swagger's Authorize button on `/docs`. See [`docs/setup/clerk.md`](docs/setup/clerk.md); the tooling lives
in `scripts/clerk/`, and `make clerk-check-config` guards the committed instance baseline
against dashboard drift.

When running the `clerk` CLI directly (the `clerk-cli` skill), this repo's rules win over
the skill's:

- **Setup goes through `make clerk-*`**, not `clerk init`. The `clerk-setup` skill that the
  other Clerk skills refer to is deliberately not installed.
- **Always pass `--app <CLERK_APP_ID> --instance dev`.** The repo is not linked to a Clerk
  application, so commands cannot find it on their own. Read the id from the root `.env`;
  only the Makefile loads that file, your shell does not.
- **Change instance settings only in `scripts/clerk/config.json`**, then run
  `make clerk-apply-config`. `clerk config patch` and `clerk enable` skip confirmation when
  an agent runs them, and leave the instance out of step with the baseline.
- **To sign in to the web app, impersonate only the users in `scripts/clerk/dev-users.json`**:
  `clerk impersonate dev-user@example.com --app <id> --instance dev --print`. The URL it
  prints works like a password, so keep it out of commits, PRs and logs.

The `server/.env.<ENV>` file is selected by the `APP_ENV` variable (default: `development`).

Install the repo's git hooks once per clone:

```bash
git config core.hooksPath .githooks
```

Two hooks live there. `pre-commit` keeps the API contract in sync (see **API
Contract** below). `pre-push` runs `make check-server` and `make check-web`
for whichever side changed since the upstream branch: ruff and Prettier in
check mode, plus ESLint. There is no CI for these, so the hook is the gate;
`make check` runs both by hand and `git push --no-verify` skips it once.
`.vscode/settings.json` formats on save with the same tools, so the hook
rarely has anything to say.

---

## API Contract

`server/openapi.json` and `web-app/packages/api-client/src/generated/` are
generated from `server/app/` and **committed**. They are a published interface,
not a build artifact: the generated tree is what the web app compiles against.

```bash
make gen-contract     # re-export the spec and regenerate the client
make check-contract   # regenerate, then fail if anything moved (what CI runs)
```

### Renaming the service (forks)

The API's title, description and `/api/v1` prefix live in `[tool.app.metadata]`
in `server/pyproject.toml`, its version in that file's `[project]`. Change them
there, run `make gen-contract`, and commit the regenerated artifacts.

They are **not** env variables on purpose: they land in the committed
`openapi.json` and in the header of every generated client file, so reading them
from a gitignored `.env.<env>` would make the artifact differ per machine and
fail `check-contract` for everyone else the moment anyone set one.
`server/.env.example`'s `PROJECT_NAME` is unrelated — it only names Docker
images and containers.

Four checkpoints, each catching what the last one lets through:

| When | What | On drift |
|---|---|---|
| You change a route | `make gen-contract`, or the **Contract: Generate** VS Code task | regenerates |
| You commit | `.githooks/pre-commit`, if the commit touches `server/app/` | regenerates, then blocks |
| You build an image | `make docker-build` / `docker-build-web` gate on `check-contract` | fails the build |
| You push | `.github/workflows/api-contract.yml` | fails CI |

Nothing runs on save, and nothing is wired into the `Dev:` task chain.
Exporting the spec imports `app.main`, so a half-finished refactor would stop
the dev servers from starting — and drift is the normal state while a route is
being written. The gates sit where an inconsistent artifact would actually
escape: a commit, an image, a push.

`git commit --no-verify` bypasses the hook for a single commit; CI still holds.

---

## Tech Stack Summary

| Layer       | Technology                                   |
|-------------|----------------------------------------------|
| Backend     | FastAPI, SQLModel, PostgreSQL 16 + pgvector  |
| AI / Agents | LangGraph, LangChain, Mem0, Langfuse         |
| Auth        | Clerk (shared across backend and frontend)   |
| Frontend    | Next.js 16 (App Router), React 19, TypeScript |
| Styling     | Tailwind CSS v4, shadcn/ui, Base UI          |
| Data        | TanStack Query v5, Zod v4                    |
| Monitoring  | Prometheus + Grafana + cAdvisor              |
| Containers  | Docker + Docker Compose                      |
