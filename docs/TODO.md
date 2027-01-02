# Deferred decisions

Decisions put off on purpose, in code that works as intended today. Each entry says what is
true now and what should trigger the decision.

Behaviour that is wrong today goes in [`BUGS.md`](./BUGS.md), and work with an issue in
[`ROADMAP.md`](./ROADMAP.md). An entry leaves this file when it is decided.

---

## Decide what remains after erasure

Erasing an account keeps the user row and its conversation rows, with the personal fields
cleared. The alternatives are deleting the rows or pointing them at one shared placeholder
user. The findings, options and open questions are in
[`gdpr-erasure-findings.md`](../server/docs/gdpr-erasure-findings.md).

**Decide before** real users sign up, because the privacy policy has to describe it.

## Background jobs

There is no worker, job queue or durable event store. Work runs inside a request, except
saving the assistant's memories, which runs as a task in the API process and is lost if the
process stops.
[#12](https://github.com/tiziaco/fullstack-b2c-nextjs-fastapi-template/issues/12) leaves them
out of scope.

**Decide when** a task is too slow for a request, or must survive a crash. Account erasure is
a likely first case
([finding 8](../server/docs/gdpr-erasure-findings.md#8-erasure-volume-at-consumer-scale)).

## Dependencies held back

| Dependency | Today | What the move involves |
|---|---|---|
| Langfuse | pinned to 3.9.1 in `server/pyproject.toml` | A new major version, and retesting the traces |
| `langchain-community` | used only by the web search tool, `server/app/agents/chatbot/tools/duckduckgo_search.py` | It is no longer maintained; the tool needs another integration |
| TypeScript 7, ESLint 10 | on 6 and 9 | Next.js's lint tooling has to support them first |

**Decide when** a project starts using the AI features (the first two), or when Next.js's lint
tooling adds support (the last).

## Web tests the suite does not have

- **`QueryProvider`'s error rules**
  (`web-app/apps/web/src/providers/query-provider.tsx`): which failures show a toast, and
  that a 4xx is not retried.
- **End-to-end tests.** Nothing drives a browser. The `*.spec.*` suffix is reserved for
  Playwright.

**Decide when** the error rules change, and when the app has a first user journey worth
protecting.

## Build settings for a second web app

One web app means one set of `NEXT_PUBLIC_*` build values. **Decide when** adding a second
app: [`making-it-yours.md`](./setup/making-it-yours.md#a-trap-worth-knowing-before-a-first-deploy)
explains what goes wrong.
