"use client"

import { useClerk } from "@clerk/nextjs"
import { useAppAuth } from "@app/auth"
import { UserDetailsPanel } from "@app/components/layout/user-panel"
import { messages } from "@app/core/constants/messages"
import { toast } from "sonner"

export function ClerkUserPanel() {
  const { isLoaded, user, signOut } = useAppAuth()
  const { openUserProfile } = useClerk()

  async function handleSignOut() {
    try {
      await signOut()
    } catch (error) {
      console.error("Sign-out failed", error)
      // Stays until acted on: after a failed attempt Clerk reports no user, so
      // the panel is a skeleton and this is the only way to try again.
      toast.error(messages.toasts.signOutFailed, {
        duration: Infinity,
        dismissible: false,
        action: { label: "Try again", onClick: () => void handleSignOut() },
      })
    }
  }

  return (
    <UserDetailsPanel
      user={
        isLoaded && user
          ? {
              name: user.name ?? "User",
              email: user.email ?? "No email",
              imageUrl: user.imageUrl ?? undefined,
            }
          : null
      }
      onSignOut={() => void handleSignOut()}
      onOpenProfile={() => openUserProfile()}
    />
  )
}
