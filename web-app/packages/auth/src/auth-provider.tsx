/**
 * The provider the app's root layout mounts, inside <body> (Core 3 wants
 * ClerkProvider there, never around <html>). A server component on purpose:
 * @clerk/nextjs's App Router ClerkProvider resolves its options on the server
 * (keys from the environment, keyless mode, and the session itself if
 * `dynamic` is ever set), which importing it into a "use client" module skips.
 */
import { ClerkProvider } from "@clerk/nextjs"
import { AuthContextProvider } from "./auth-context"

export function AuthProvider({
  children,
  signOutUrl,
}: {
  children: React.ReactNode
  /** The app's route to land on after sign-out. */
  signOutUrl?: string
}) {
  return (
    <ClerkProvider>
      <AuthContextProvider signOutUrl={signOutUrl}>
        {children}
      </AuthContextProvider>
    </ClerkProvider>
  )
}
