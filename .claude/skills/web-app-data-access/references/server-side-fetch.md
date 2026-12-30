# Hand-written server fetch

For Server Components, route handlers, `proxy.ts` and node scripts — anywhere no React context
exists, so `useApiFetch` and every generated hook are unavailable.

**Nothing in the repo does this yet.** The template ships no example domain, so the first one written
sets the precedent. Follow this shape.

## What you are taking on

The generated client gave you four things for free. On this path you own all four:

| | Generated hook | Here |
|---|---|---|
| Auth | live Clerk token via `useAppAuth()` | you call `auth()` and set the header |
| Types | from the committed contract | **still from the contract** — see below |
| Errors | always `ApiError` | you throw it yourself |
| Error copy | `QueryProvider` toasts curated copy | no provider — you handle it |

Only the auth and error plumbing is genuinely yours to write. **Types are not.** Importing from
`@app/api-client/types` still applies — a hand-written request or response type is a bug on this path
too.

## The base URL trap

`NEXT_PUBLIC_API_URL` is the **browser's** view of the API. In dev it is
`http://localhost:8100` (`docker-compose.dev.yml:11`, `apps/web/.env.example:2`) — the port Compose
publishes to the host.

Server-side code running **inside the web container** resolves `localhost:8100` to the web container
itself, not to the API. The request fails with a connection error that looks nothing like a config
problem.

Container-internal traffic must address the service by its Compose name. `API_INTERNAL_URL` exists for
this: both Compose files set it on the `web` service, defaulting to `http://server:8000`. It is
unset on the native path, hence the fallback in the example below.

This does not bite on the native path (`Dev: All`), where the API really is on `localhost:8100`.
That asymmetry is what makes it easy to ship broken.

Read `NEXT_PUBLIC_*` on the server only when you have confirmed the address is right from inside the
container.

## Shape

Put the helper next to the route that uses it — `apps/web/src/app/(dashboard)/<route>/data.ts`. Do
**not** start `apps/web/src/lib/api/`; `web-app/CLAUDE.md` forbids that directory, and the reason is that
it becomes a second, hand-maintained API layer competing with the generated one.

```ts
// apps/web/src/app/(dashboard)/<route>/data.ts
import "server-only"

import { auth } from "@clerk/nextjs/server"
import { ApiError } from "@app/api-client"
import type { SomeResponse } from "@app/api-client/types"

function baseUrl(): string {
  // See "The base URL trap" above before reusing NEXT_PUBLIC_API_URL here.
  const url = process.env.API_INTERNAL_URL ?? process.env.NEXT_PUBLIC_API_URL
  if (!url) throw new Error("API base URL is not set")
  return url.replace(/\/+$/, "")
}

export async function getSomething(): Promise<SomeResponse> {
  const { getToken } = await auth()
  const token = await getToken()

  const response = await fetch(`${baseUrl()}/api/v1/something`, {
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  })

  if (!response.ok) {
    // Mirror useApiFetch: never response.statusText — the reason phrase is
    // server-supplied text. status, body and requestId carry enough to debug.
    throw new ApiError(
      `HTTP ${response.status}`,
      response.status,
      await response.json().catch(() => null),
      response.headers.get("x-request-id"),
    )
  }

  return (await response.json()) as SomeResponse
}
```

`import "server-only"` is the guard that matters: it turns an accidental client import into a build
error rather than a leaked token at runtime.

## Errors have no toast here

`QueryProvider` is a client provider. Nothing on this path catches the throw, so an `ApiError` from a
Server Component becomes the nearest `error.tsx` boundary.

That boundary must obey the same rule as the toasts: map `error.status` to copy in
`@app/core/constants/messages`. It must never render `error.message` or `error.body` — server
payloads may carry stack traces or internal route names.

If you add an `error.tsx` for this, keep its mapping consistent with `toastForError` in
`apps/web/src/providers/query-provider.tsx`. Two mappings that drift are worse than one.

## Caching

`next: { revalidate, tags }` gives the App Router cache, which is shared across users and survives
navigation. That is the one real advantage of the server path, but **only for a route called without
a token.** Next includes the `Authorization` header in the cache key, so an authenticated response is
never shared between users, and because Clerk session tokens are short-lived the entry is soon
unreachable even for the same user. That is why the example above sets no `next` option.

For a public route, drop the `Authorization` header and pair the cache with an invalidation:
`updateTag("<tag>")` in the Server Action that mutates the resource, or `revalidateTag("<tag>", "max")`
in a route handler (Next 16 requires the second argument). A `revalidate` with no invalidation path is
a cache you cannot correct.

Do not cache a per-user response, including through `unstable_cache` or `"use cache"`, whose keys do
not contain the token unless you put the user in them. Per-user data belongs on the client path, where
`useApiFetch` scopes it to the live session.
