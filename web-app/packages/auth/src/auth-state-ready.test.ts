import { afterEach, describe, expect, it, vi } from "vitest"

import { AUTH_STATE_TIMEOUT_MS, authStateReady } from "./auth-state-ready"

type Listener = (resources: { session?: unknown }) => void

/** A stand-in for Clerk: a current session and the listeners it notifies. */
function fakeClerk(
  session: unknown,
  { notifyOnSubscribe }: { notifyOnSubscribe?: unknown } = {},
) {
  const listeners = new Set<Listener>()
  const unsubscribe = vi.fn()
  const source = {
    session,
    addListener: vi.fn((listener: Listener) => {
      listeners.add(listener)
      if (notifyOnSubscribe !== undefined)
        listener({ session: notifyOnSubscribe })
      return () => {
        unsubscribe()
        listeners.delete(listener)
      }
    }),
  }
  const emit = (next: unknown) => {
    source.session = next
    for (const listener of [...listeners]) listener({ session: next })
  }
  return { source, emit, unsubscribe, listeners }
}

async function settledState(promise: Promise<void>) {
  let state = "pending"
  promise.then(
    () => (state = "resolved"),
    () => (state = "rejected"),
  )
  await new Promise((r) => setTimeout(r, 0))
  return state
}

afterEach(() => {
  vi.useRealTimers()
})

describe("authStateReady", () => {
  it.each([
    ["signed in", { id: "sess_1" }],
    ["signed out", null],
  ])("resolves at once when %s", async (_, session) => {
    const { source } = fakeClerk(session)
    expect(await settledState(authStateReady(source))).toBe("resolved")
    expect(source.addListener).not.toHaveBeenCalled()
  })

  // Signing in swaps the session, and while it does Clerk reports no
  // session (undefined). Queries started then went out without a token.
  it("waits while the session is unknown, then resolves", async () => {
    const { source, emit, unsubscribe } = fakeClerk(undefined)
    const ready = authStateReady(source)
    expect(await settledState(ready)).toBe("pending")

    emit({ id: "sess_1" })
    expect(await settledState(ready)).toBe("resolved")
    expect(unsubscribe).toHaveBeenCalledTimes(1)
  })

  it("resolves when the session settles as signed out", async () => {
    const { source, emit } = fakeClerk(undefined)
    const ready = authStateReady(source)
    emit(null)
    expect(await settledState(ready)).toBe("resolved")
  })

  it("keeps waiting through changes that leave the session unknown", async () => {
    const { source, emit } = fakeClerk(undefined)
    const ready = authStateReady(source)
    emit(undefined)
    expect(await settledState(ready)).toBe("pending")
  })

  it("handles a settled session reported during subscription", async () => {
    const { source, listeners } = fakeClerk(undefined, {
      notifyOnSubscribe: { id: "sess_1" },
    })
    expect(await settledState(authStateReady(source))).toBe("resolved")
    expect(listeners.size).toBe(0)
  })

  it("rejects when the session never settles, and stops listening", async () => {
    vi.useFakeTimers()
    const { source, unsubscribe } = fakeClerk(undefined)
    const ready = authStateReady(source)
    const outcome = expect(ready).rejects.toThrow(/did not settle/)

    await vi.advanceTimersByTimeAsync(AUTH_STATE_TIMEOUT_MS)
    await outcome
    expect(unsubscribe).toHaveBeenCalledTimes(1)
  })
})
