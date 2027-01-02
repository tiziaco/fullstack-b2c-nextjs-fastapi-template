# Roadmap

What shipped and what is planned. An issue holds the scope of its change, and a pull request
holds what was done; this file only lists and orders them.

When a planned change merges, move its row to **Shipped** and link the pull request.

Known defects that have no issue are in [`BUGS.md`](./BUGS.md), and deferred decisions in
[`TODO.md`](./TODO.md).

## Planned

In the order the dependencies allow.

| Issue | Change | Depends on |
|---|---|---|
| [#11](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/11) | Server: commit before the response, log handled errors correctly, reject an unknown `APP_ENV` | none |
| [#16](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/16) | Web tests in pre-push, optional OpenAI key, status dot, settings dialog | none |
| [#18](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/18), part 1 | Docs: product, roadmap, known bugs, deferred decisions | none |
| [#12](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/12) | Server: organise by feature module, with enforced boundaries | #11 |
| [#17](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/17) | Server: `LOG_LEVEL` sets the log level, `DEBUG` is removed | #11 |
| [#13](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/13) | Server: move conversation queries into a repository | #12 |
| [#18](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/18), part 2 | Docs: architecture and data model | #12 |
| [#14](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/14) | Server: conversation names, erasure gaps, untested migrations | #13 |
| [#15](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/15) | Server: PostgreSQL 18 and UUID v7 primary keys. **Breaking:** every checkout drops its database volume | #14 |
| [#18](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/18), part 3 | Docs: updates for PostgreSQL 18 and the new keys | #15 |

## Shipped

Newest first.

| Pull request | Change | Merged |
|---|---|---|
| [#10](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/10) | Git worktrees run side by side, each on its own ports | 2 Jan 2027 |
| [#9](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/9) | Redesigned sidebar that remembers whether it was collapsed | 31 Dec 2026 |
| [#8](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/8) | Session handling behind `@app/auth`; one user's data never outlives their session in the browser | 30 Dec 2026 |
| [#7](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/7) | The API rejects tokens from pending Clerk sessions | 30 Dec 2026 |
| [#6](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/6) | Skills and guides match the code; LLM rate limits and timeouts are retried | 30 Dec 2026 |
| [#5](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/5) | Dependency updates and Clerk Core 3 | 30 Dec 2026 |
| [#4](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/4) | Scripted OAuth client for Swagger's Authorize button | 30 Dec 2026 |
| [#3](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/3) | Web test suite | 16 Sep 2026 |
| [#2](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/2) | Shared UI split into `core`, `ui` and `components` | 16 Sep 2026 |
| [#1](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/pull/1) | Scripted Clerk setup; no blank page after sign-in | 16 Sep 2026 |
