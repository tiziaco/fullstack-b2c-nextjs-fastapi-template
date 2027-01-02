# Documentation

## Start here

| Doc | What it covers |
|---|---|
| [`setup/clerk.md`](./setup/clerk.md) | Clerk dashboard setup — the `role` claim, keys, `ALLOWED_ORIGINS`. **Do this first; nothing authenticates without it.** |
| [`setup/clerk-webhooks.md`](./setup/clerk-webhooks.md) | Webhook endpoint, signing secret, and the ngrok tunnel for local delivery |
| [`setup/infrastructure.md`](./setup/infrastructure.md) | The root `.env`, and the Prometheus/Grafana/cAdvisor stack — what it covers, and what production does not |
| [`setup/making-it-yours.md`](./setup/making-it-yours.md) | Renaming the template for your project — service identity, branding, deploy names |
| [`setup/deploy-dokploy.md`](./setup/deploy-dokploy.md) | Dokploy/Traefik operational facts for a first deploy — what `make deploy-check` cannot exercise |

## Product and planning

| Doc | What it covers |
|---|---|
| [`product/README.md`](./product/README.md) | How product docs are written, and the list of them |
| [`product/prd-mvp.md`](./product/prd-mvp.md) | The first release: a skeleton for your project to fill in |
| [`product/features/account.md`](./product/features/account.md) | Sign-up, sign-in, roles, the profile, deleting an account |
| [`ROADMAP.md`](./ROADMAP.md) | What shipped and what is planned |
| [`BUGS.md`](./BUGS.md) | What is wrong today, with steps to reproduce it |
| [`TODO.md`](./TODO.md) | Decisions deferred on purpose; nothing in it is broken |

## Reference

| Doc | What it covers |
|---|---|
| [`api-client-codegen-setup.md`](./api-client-codegen-setup.md) | Rebuild guide for the OpenAPI → orval → TanStack Query pipeline |

Service-level docs live next to their code:

- [`../server/docs/authentication.md`](../server/docs/authentication.md) — how the server verifies a token and provisions a user
- [`../server/docs/gdpr-compliance-guide.md`](../server/docs/gdpr-compliance-guide.md) and [`gdpr-erasure-findings.md`](../server/docs/gdpr-erasure-findings.md)
- [`../CLAUDE.md`](../CLAUDE.md), [`../server/CLAUDE.md`](../server/CLAUDE.md), [`../web-app/CLAUDE.md`](../web-app/CLAUDE.md) — working conventions, and the most detailed operational notes in the repo
