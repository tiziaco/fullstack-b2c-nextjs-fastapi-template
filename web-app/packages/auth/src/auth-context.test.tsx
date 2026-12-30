import type { ReactNode } from "react"
import { renderHook, waitFor } from "@testing-library/react"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

import { AuthContextProvider, useAppAuth } from "./auth-context"

// Only Clerk's hooks are mocked: the mapping from them to the seam's
// vendor-free context is what is under test.
type SessionListener = (resources: { session?: unknown }) => void
const clerk = vi.hoisted(() => ({
  isLoaded: true,
  getToken: vi.fn(async () => "jwt" as string | null),
  sessionClaims: { role: "user" } as Record<string, unknown> | null,
  user: null as Record<string, unknown> | null,
  // useAuth().userId: undefined while Clerk settles, null when signed out.
  userId: "user_ada" as string | null | undefined,
  endSession: vi.fn(),
  // useClerk(): the session getToken waits on, undefined until it settles, and
  // the client whose sessions say whether signing out worked.
  instance: {
    client: { signedInSessions: [] as unknown[] },
    session: { id: "sess_1" } as unknown,
    listeners: new Set<SessionListener>(),
    addListener(listener: SessionListener) {
      clerk.instance.listeners.add(listener)
      return () => clerk.instance.listeners.delete(listener)
    },
  },
}))

function settleSession(session: unknown) {
  clerk.instance.session = session
  for (const listener of [...clerk.instance.listeners]) listener({ session })
}

vi.mock("@clerk/nextjs", () => ({
  useAuth: () => ({
    isLoaded: clerk.isLoaded,
    userId: clerk.userId,
    sessionClaims: clerk.sessionClaims,
    getToken: clerk.getToken,
    signOut: clerk.endSession,
  }),
  useUser: () => ({ user: clerk.user }),
  useClerk: () => clerk.instance,
}))

const ada = {
  firstName: "Ada",
  lastName: "Lovelace",
  primaryEmailAddress: { emailAddress: "ada@test.dev" },
  imageUrl: "https://img.test/ada.png",
}

function renderAuth(signOutUrl?: string) {
  function Wrapper({ children }: { children: ReactNode }) {
    return (
      <AuthContextProvider signOutUrl={signOutUrl}>
        {children}
      </AuthContextProvider>
    )
  }
  return renderHook(() => useAppAuth(), { wrapper: Wrapper })
}

// jsdom never navigates; swap location so assign() and reload() are observable.
const assign = vi.fn()
const reload = vi.fn()
const realLocation = window.location

beforeEach(() => {
  clerk.isLoaded = true
  clerk.getToken.mockClear()
  clerk.instance.session = { id: "sess_1" }
  clerk.instance.listeners.clear()
  clerk.instance.client.signedInSessions = [{ id: "sess_1" }]
  clerk.userId = "user_ada"
  clerk.sessionClaims = { role: "user" }
  clerk.user = null
  clerk.endSession.mockReset()
  assign.mockReset()
  reload.mockReset()
  Object.defineProperty(window, "location", {
    configurable: true,
    value: { ...realLocation, assign, reload },
  })
})

afterEach(() => {
  Object.defineProperty(window, "location", {
    configurable: true,
    value: realLocation,
  })
})

describe("role", () => {
  it("narrows the session token's role claim", () => {
    expect(renderAuth().result.current.role).toBe("user")
  })

  it.each([[null], [{}], [{ role: "hacker" }]])(
    "is null for the claims %j",
    (claims) => {
      clerk.sessionClaims = claims
      expect(renderAuth().result.current.role).toBeNull()
    },
  )
})

describe("user", () => {
  it("is AppUser: these four fields and no vendor field", () => {
    clerk.user = ada
    expect(renderAuth().result.current.user).toEqual({
      name: "Ada Lovelace",
      firstName: "Ada",
      email: "ada@test.dev",
      imageUrl: "https://img.test/ada.png",
    })
  })

  it.each([
    [{ firstName: "Ada", lastName: null }, "Ada"],
    [{ firstName: null, lastName: "Lovelace" }, "Lovelace"],
    [{ firstName: null, lastName: null }, null],
    [{ firstName: "", lastName: "" }, null],
  ])("builds the name from %j as %j", (parts, name) => {
    clerk.user = { ...ada, ...parts }
    expect(renderAuth().result.current.user?.name).toBe(name)
  })

  it.each([
    [{ firstName: "Ada" }, "Ada"],
    [{ firstName: null }, null],
    [{ firstName: "" }, null],
  ])("reads firstName from %j as %j", (parts, firstName) => {
    clerk.user = { ...ada, ...parts }
    expect(renderAuth().result.current.user?.firstName).toBe(firstName)
  })

  it("has a null email without a primary address", () => {
    clerk.user = { ...ada, primaryEmailAddress: null }
    expect(renderAuth().result.current.user?.email).toBeNull()
  })

  it("has a null imageUrl when Clerk's is empty", () => {
    clerk.user = { ...ada, imageUrl: "" }
    expect(renderAuth().result.current.user?.imageUrl).toBeNull()
  })

  it("is null without a Clerk user", () => {
    expect(renderAuth().result.current.user).toBeNull()
  })
})

describe("getToken", () => {
  // Signing in switches sessions, and until the switch ends Clerk has
  // no session and answers null. The page's queries went out without a token
  // and failed with 401 or 403.
  it("waits for the session to settle before asking for a token", async () => {
    clerk.instance.session = undefined
    let token: string | null | undefined
    void renderAuth()
      .result.current.getToken()
      .then((t) => {
        token = t
      })
    await new Promise((r) => setTimeout(r, 0))
    expect(clerk.getToken).not.toHaveBeenCalled()

    settleSession({ id: "sess_2" })
    await waitFor(() => expect(token).toBe("jwt"))
  })

  it("asks straight away once the session is known", async () => {
    expect(await renderAuth().result.current.getToken()).toBe("jwt")
    expect(clerk.getToken).toHaveBeenCalledTimes(1)
  })

  // On the server the session never settles, so waiting for it only delays
  // Clerk's own error by the full timeout.
  it("fails at once during server rendering", async () => {
    clerk.instance.session = undefined
    clerk.getToken.mockRejectedValueOnce(new Error("browser only"))
    const { getToken } = renderAuth().result.current

    vi.stubGlobal("window", undefined)
    const token = getToken()
    vi.unstubAllGlobals()

    await expect(token).rejects.toThrow("browser only")
  })
})

/** Clerk's signOut when it works: no session left, then the callback runs. */
async function endSessions(callback: () => void) {
  clerk.instance.client.signedInSessions = []
  callback()
}

describe("signOut", () => {
  it("navigates only once the session has ended", async () => {
    let finish!: () => void
    const request = new Promise<void>((resolve) => {
      finish = resolve
    })
    clerk.endSession.mockImplementation(async (callback) => {
      await request
      await endSessions(callback)
    })
    const { result } = renderAuth("/sign-in")

    const done = result.current.signOut()
    expect(clerk.endSession).toHaveBeenCalledOnce()
    expect(assign).not.toHaveBeenCalled()

    finish()
    await done
    expect(assign).toHaveBeenCalledExactlyOnceWith("/sign-in")
  })

  it("defaults to / without a signOutUrl", async () => {
    clerk.endSession.mockImplementation(endSessions)

    await renderAuth().result.current.signOut()
    expect(assign).toHaveBeenCalledExactlyOnceWith("/")
  })

  it("navigates when there was no session left to end", async () => {
    clerk.endSession.mockResolvedValue(undefined) // Clerk skips the callback
    await renderAuth("/sign-in").result.current.signOut()
    expect(assign).toHaveBeenCalledExactlyOnceWith("/sign-in")
  })

  // Clerk swallows a network error and carries on as if signed out: callback,
  // then a route refresh. Offline, that refresh replaces the page with the
  // browser's error page, so the callback has to stop it.
  it("stays, rejects and stops Clerk when the session is still alive", async () => {
    const refreshRoute = vi.fn()
    clerk.endSession.mockImplementation(async (callback) => {
      await callback()
      refreshRoute()
    })
    const { result } = renderAuth("/sign-in")

    await expect(result.current.signOut()).rejects.toThrow("still active")
    expect(refreshRoute).not.toHaveBeenCalled()
    expect(assign).not.toHaveBeenCalled()
  })

  it("stays and rejects when Clerk rejects", async () => {
    clerk.endSession.mockRejectedValue(new Error("500"))
    const { result } = renderAuth("/sign-in")

    await expect(result.current.signOut()).rejects.toThrow("500")
    expect(assign).not.toHaveBeenCalled()
  })
})

describe("when the signed-in user changes", () => {
  function changeUser(...userIds: (string | null | undefined)[]) {
    clerk.userId = userIds[0]
    const { rerender } = renderAuth()
    for (const userId of userIds.slice(1)) {
      clerk.userId = userId
      rerender()
    }
  }

  it.each([
    ["another user takes over", ["user_ada", "user_bob"]],
    ["the session ends elsewhere", ["user_ada", null]],
    ["Clerk settles on another user", ["user_ada", undefined, "user_bob"]],
  ])("reloads the document when %s", (_, userIds) => {
    changeUser(...userIds)
    expect(reload).toHaveBeenCalledOnce()
  })

  it.each([
    ["Clerk loads", [undefined, "user_ada"]],
    ["someone signs in", [undefined, null, "user_ada"]],
    ["the same user settles again", ["user_ada", undefined, "user_ada"]],
  ])("does not reload when %s", (_, userIds) => {
    changeUser(...userIds)
    expect(reload).not.toHaveBeenCalled()
  })

  it("leaves the navigation to signOut while it runs", async () => {
    clerk.endSession.mockImplementation(endSessions)
    const { result, rerender } = renderAuth("/sign-in")

    const done = result.current.signOut()
    clerk.userId = null
    rerender()
    await done

    expect(reload).not.toHaveBeenCalled()
    expect(assign).toHaveBeenCalledExactlyOnceWith("/sign-in")
  })

  // After a failed sign-out Clerk's token refresh can settle the tab on no
  // session. The reload is what recovers it.
  it("still reloads after a sign-out that failed", async () => {
    clerk.endSession.mockRejectedValue(new Error("500"))
    const { result, rerender } = renderAuth("/sign-in")
    await expect(result.current.signOut()).rejects.toThrow("500")

    clerk.userId = null
    rerender()

    expect(reload).toHaveBeenCalledOnce()
  })
})
