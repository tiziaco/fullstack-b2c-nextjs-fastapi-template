# Product docs

What the product does and why. How the code does it belongs in the code's own docs, not here.

| Doc | Scope | Status |
|---|---|---|
| [`prd-mvp.md`](./prd-mvp.md) | The first release: a skeleton to fill in | `draft` |
| [`features/account.md`](./features/account.md) | Sign-up, sign-in, roles, the profile, deleting an account | `shipped` |

## Conventions

- **Read the feature doc before designing a change to that feature.** If the change alters
  what the doc says, update the doc in the same PR.
- **One file per feature**, in `features/`, named for the feature. The PRD says what is in
  a release and links to the feature docs.
- **Each fact has one home.** Other docs link to it. A product doc describes behaviour; it
  does not list tables, endpoints or settings that the code already defines.
- **Every doc opens with a status block**: status, scope, related docs.
- **A doc keeps its file name when it is rewritten.** Git holds the earlier version.

| Status | Meaning |
|---|---|
| `draft` | Still being worked out. Do not build from it |
| `agreed` | Decided. Build from it; changing it needs a reason |
| `shipped` | Describes what the product does today |

Known defects go in [`../BUGS.md`](../BUGS.md), deferred decisions in
[`../TODO.md`](../TODO.md), and planned work in [`../ROADMAP.md`](../ROADMAP.md).
