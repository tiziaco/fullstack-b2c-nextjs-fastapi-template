/**
 * Clerk's session as getToken needs it: undefined until Clerk knows whether
 * there is one, and again while signing in switches sessions; then a session,
 * or null when signed out. `useClerk()` satisfies this.
 */
export interface SessionSource {
  readonly session: unknown
  addListener(listener: (resources: { session?: unknown }) => void): () => void
}

/** Past this, a session that never settles fails the request instead of hanging it. */
export const AUTH_STATE_TIMEOUT_MS = 10_000

/**
 * Resolves once the session is known, signed in or signed out. Unlike Firebase's
 * `authStateReady()`, it checks the current state on each call: Clerk unsettles
 * again while switching sessions, so a promise kept from the first load would not
 * cover the switch. Rejects after `timeoutMs`.
 */
export function authStateReady(
  source: SessionSource,
  timeoutMs = AUTH_STATE_TIMEOUT_MS,
): Promise<void> {
  if (source.session !== undefined) return Promise.resolve()
  return new Promise((resolve, reject) => {
    let done = false
    // Clerk may call the listener while subscribing, before unsubscribe exists.
    let subscribed = false
    const finish = (settle: () => void) => {
      if (done) return
      done = true
      clearTimeout(timer)
      if (subscribed) unsubscribe()
      settle()
    }
    const timer = setTimeout(
      () =>
        finish(() =>
          reject(new Error(`Auth state did not settle within ${timeoutMs}ms`)),
        ),
      timeoutMs,
    )
    const unsubscribe = source.addListener(({ session }) => {
      if (session !== undefined) finish(resolve)
    })
    subscribed = true
    if (done) unsubscribe()
  })
}
