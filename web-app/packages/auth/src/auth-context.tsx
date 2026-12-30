/**
 * AuthContextProvider and useAppAuth hook.
 *
 * Portability seam: AuthContextProvider wraps Clerk's hooks to derive identity
 * and role, and AuthProvider (auth-provider.tsx) mounts it under ClerkProvider.
 * When migrating to WorkOS, only those two files change.
 * All components call useAppAuth() — they never call useAuth() or useUser()
 * directly — and the context exposes no vendor type.
 */
"use client"

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
} from "react"
import { useAuth, useClerk, useUser } from "@clerk/nextjs"
import { authStateReady } from "./auth-state-ready"
import { getUserRole, Role } from "./permissions"

/** The signed-in user's profile, as the vendor reports it. */
export interface AppUser {
  /** Full name, or null when the profile has none. */
  name: string | null
  /** First name, or null when the profile has none. */
  firstName: string | null
  email: string | null
  imageUrl: string | null
}

interface AuthContextValue {
  /** The signed-in user, or null while loading or signed out. */
  user: AppUser | null
  /** The current user's platform role, or null if absent or unrecognised. */
  role: Role | null
  /** True once Clerk has finished initialising the session. */
  isLoaded: boolean
  /**
   * A fresh JWT for the current session, or null when signed out. Called before
   * the session is known (while Clerk loads, or while signing in switches
   * sessions) it waits rather than answering null, and rejects if the session
   * never settles. The only sanctioned way to reach a bearer token:
   * @app/api-client's mutator consumes it, which is what keeps that package off
   * Clerk and on this seam.
   *
   * Also rejects when the browser is offline, and during server rendering, so
   * call it from an effect, event handler or query, never while rendering.
   */
  getToken: () => Promise<string | null>
  /**
   * End the session, then load `signOutUrl` as a new document. A router push
   * would keep the heap — every cache and context the previous user filled —
   * alive across a trust boundary.
   *
   * Rejects, without navigating, when the session could not be ended: the user
   * is still signed in, so the caller must say so and offer another try.
   */
  signOut: () => Promise<void>
}

const AuthContext = createContext<AuthContextValue>({
  user: null,
  role: null,
  isLoaded: false,
  getToken: async () => null,
  signOut: async () => {},
})

/**
 * Needs ClerkProvider above it; apps mount AuthProvider, which supplies both.
 * `signOutUrl` is the app's route, hence a prop.
 */
export function AuthContextProvider({
  children,
  signOutUrl = "/",
}: {
  children: React.ReactNode
  signOutUrl?: string
}) {
  const {
    isLoaded,
    userId,
    sessionClaims,
    getToken: clerkGetToken,
    signOut: endSession,
  } = useAuth()
  const { user: clerkUser } = useUser()
  const role = getUserRole(sessionClaims?.role as string | undefined)

  const user = useMemo<AppUser | null>(
    () =>
      clerkUser
        ? {
            name:
              [clerkUser.firstName, clerkUser.lastName]
                .filter(Boolean)
                .join(" ") || null,
            firstName: clerkUser.firstName || null,
            email: clerkUser.primaryEmailAddress?.emailAddress ?? null,
            imageUrl: clerkUser.imageUrl || null,
          }
        : null,
    [clerkUser],
  )

  // Signing in switches sessions, and until the switch ends Clerk has no
  // session: its getToken answers null and the request goes out anonymous. So
  // wait for the session to settle first.
  const clerk = useClerk()
  const getToken = useCallback(async () => {
    // On the server no session ever settles; Clerk rejects at once, saying why.
    if (typeof window === "undefined") return clerkGetToken()
    await authStateReady(clerk)
    return clerkGetToken()
  }, [clerk, clerkGetToken])

  const signingOut = useRef(false)
  const signOut = useCallback(async () => {
    signingOut.current = true
    // The callback replaces Clerk's own navigation, a router push. Clerk swallows
    // a network error and runs it anyway, so ask the client what is left. Throwing
    // here also stops the route refresh that follows, which offline would replace
    // the page with the browser's error page.
    try {
      await endSession(() => {
        if (clerk.client?.signedInSessions.length) {
          throw new Error("Sign-out failed: the session is still active")
        }
      })
    } catch (error) {
      // Still here, so the reload below has to work again.
      signingOut.current = false
      throw error
    }
    window.location.assign(signOutUrl)
  }, [clerk, endSession, signOutUrl])

  // The session can also end or change hands without signOut(): in another tab,
  // by expiry, by revocation. Same trust boundary, so same rule: a new document.
  // Signed out, proxy.ts then sends it to sign-in. undefined is Clerk settling.
  const lastUserId = useRef<string | null>(null)
  useEffect(() => {
    if (userId === undefined) return
    const changed = lastUserId.current !== null && lastUserId.current !== userId
    lastUserId.current = userId
    if (changed && !signingOut.current) window.location.reload()
  }, [userId])

  return (
    <AuthContext.Provider value={{ user, role, isLoaded, getToken, signOut }}>
      {children}
    </AuthContext.Provider>
  )
}

/**
 * Hook for the current user's identity and role.
 *
 * Never call useAuth() or useUser() directly in a component, and always check
 * isLoaded before rendering role-dependent UI.
 */
export function useAppAuth(): AuthContextValue {
  return useContext(AuthContext)
}
