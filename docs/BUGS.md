# Known bugs

Behaviour that is wrong today, in merged code. Each entry says what is wrong, how to
reproduce it, why it has gone unnoticed, and what fixing it would involve.

A bug leaves this file when it is fixed. If a test pins the broken behaviour, invert it rather
than delete it, so the fix is what makes it pass.

Bugs that have an issue are not repeated here: see [`ROADMAP.md`](./ROADMAP.md). Decisions
deferred on purpose are in [`TODO.md`](./TODO.md).

---

## Server

### Removing a name in Clerk leaves it on the platform

**Where:** `_apply_profile` in `server/app/integrations/clerk/webhooks/handlers/user.py`, and
`UserRepository.update_from_clerk` in `server/app/services/user/repository.py`

When a person clears their first or last name, Clerk sends `user.updated` with `null` for it.
`update_from_clerk` reads `None` as "leave alone", so the old name stays on the user row and
`GET /api/v1/auth/me` keeps returning it.

**Reproduce:** pass `handle_user_updated` a payload with `"first_name": None` for a user who
has a first name. The name is unchanged afterwards.

**Why nobody noticed:** changing a name works, and no screen shows the platform's copy. The
sidebar reads the name from Clerk.

**Fixing it:** let the repository tell "not given" from "cleared", and have the webhook pass
a cleared name as cleared.

### Erasure reports success when deleting memories fails

**Where:** `delete_user_memory` in `server/app/agents/shared/memory/factory.py`

[Finding 4](../server/docs/gdpr-erasure-findings.md#4-mem0-deletion-failure-is-silent) of the
erasure findings describes it.

**Reproduce:** make `create_memory` raise, then call `delete_user_memory`. It logs the error
and returns normally.

**Why nobody noticed:** it needs the memory store to fail during an erasure, and the only
sign is a log line.

**Fixing it:** let the exception propagate, as checkpoint deletion does. Decide at the same
time how a failed erasure is retried.

### In tests, going over a rate limit returns 500 and affects later tests

**Where:** the client fixtures in `server/tests/conftest.py`

The handler for a 429 reads `app.state.limiter`, which only the app's startup sets
(`lifespan()` in `server/app/main.py`). The fixtures do not run startup, so the handler fails
with `AttributeError` and the response is a 500. The counts live in one shared limiter that
nothing resets, so one test's requests count against the next. The running app is not
affected.

**Reproduce:** in a test, call `GET /` 11 times. Its limit is 10 a minute, and the 11th
response is a 500 instead of a 429. So is the first call in the next test.

**Why nobody noticed:** no test expects a 429 or sends enough requests to reach a limit.

**Fixing it:** an autouse fixture that sets `app.state.limiter` and resets the limiter before
each test.

---

## Web app

### Sidebar nav sub-items never render

**Status:** open. Dormant — nothing in the template triggers it.
**Where:** `web-app/packages/components/src/layout/nav-sidebar.tsx`, the `item.items` branch of `MenuNavigator`
**Pinned by:** `web-app/packages/components/src/layout/nav-sidebar.test.tsx` →
`"does not render sub-items: the panel is closed and has no trigger"`

#### What is wrong

A `NavItem` with an `items` array takes the collapsible branch, which renders its
sub-items inside `<CollapsibleContent>`. They never appear, and nothing the user can do
will make them appear.

Base UI's `Collapsible` opens via one of three things: a `defaultOpen` prop (uncontrolled,
starts open), a controlled `open` prop, or a `CollapsibleTrigger` inside it that the user
clicks. `MenuNavigator` supplies **none** of them:

```tsx
<Collapsible key={item.title} className="group/collapsible">
```

`CollapsibleContent` is Base UI's `Panel`, whose `keepMounted` defaults to `false`; it
renders only when `keepMounted || hiddenUntilFound || mounted`. Closed with no way to
open means the sub-items produce no DOM at all — this is not a styling or z-index problem.

`CollapsibleTrigger` is exported from `web-app/packages/ui/src/index.ts` and imported nowhere.

#### Reproducing it

Give any nav item an `items` array:

```ts
export const HUB_NAV: NavItem[] = [
  {
    title: "Home",
    url: "/home",
    icon: HomeIcon,
    items: [{ title: "Reports", url: "/home/reports" }],
  },
]
```

The "Home" entry renders and links correctly. "Reports" is absent from the DOM. The
rendered `[data-slot="collapsible"]` element carries `data-closed=""`.

#### Why nobody noticed

`HUB_NAV` (`web-app/apps/web/src/lib/hub-nav.ts`) has a single flat entry, and its commented-out
example is flat too. Nothing in the app constructs a `NavItem` with sub-items,
so the branch runs only in tests. `NavItem.items` is part of the public type
(`web-app/packages/core/src/types/nav.ts`), which makes this a likely early step for a fork adding
second-level navigation.

#### Fixing it

Pick the intended behaviour first — these are genuinely different products:

| Option | Behaviour | Cost |
|---|---|---|
| `defaultOpen` | Sub-items always visible; the group never collapses | One prop |
| `defaultOpen={isActive}` | The active section expands, others stay shut | One prop; probably the original intent |
| Add a `CollapsibleTrigger` | A real toggle the user controls | A new control, plus the caveat below |

There is a second-order problem for the trigger option: the top-level row is itself a
`<Link href={item.url}>`, so clicking it navigates. A chevron would have to be a separate
control beside the link, not the link itself — which also means deciding what a parent
item's own `url` means once it has children.

Whichever is chosen, invert the test named above; it currently asserts the broken
behaviour on purpose.
