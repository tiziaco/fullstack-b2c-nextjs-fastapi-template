import { render, screen } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { SidebarProvider } from "@app/ui"
import { Toaster } from "@app/ui/sonner"
import { beforeEach, describe, expect, it, vi } from "vitest"

import { ClerkUserPanel } from "./clerk-user-panel"

// ClerkUserPanel is a pure adapter between @app/auth, Clerk's profile window and
// UserDetailsPanel. How Clerk's user becomes AppUser is tested in packages/auth.
const mocks = vi.hoisted(() => ({
  auth: {} as Record<string, unknown>,
  signOut: vi.fn(async () => {}),
  clerk: { openUserProfile: vi.fn(), signOut: vi.fn() },
}))

vi.mock("@app/auth", () => ({ useAppAuth: () => mocks.auth }))
vi.mock("@clerk/nextjs", () => ({ useClerk: () => mocks.clerk }))

function setAuth(overrides: Record<string, unknown> = {}) {
  mocks.auth = {
    isLoaded: true,
    user: { name: "Ada Lovelace", email: "ada@test.dev", imageUrl: null },
    signOut: mocks.signOut,
    ...overrides,
  }
}

// UserDetailsPanel calls useSidebar(). See nav-sidebar.test.tsx on the wrapper.
function renderPanel() {
  render(<ClerkUserPanel />, { wrapper: SidebarProvider })
}

async function pick(item: RegExp) {
  await userEvent.click(screen.getByRole("button", { name: /Ada Lovelace/ }))
  await userEvent.click(await screen.findByRole("menuitem", { name: item }))
}

beforeEach(() => {
  vi.clearAllMocks()
  setAuth()
})

describe("ClerkUserPanel", () => {
  it("maps a loaded user onto the panel", () => {
    renderPanel()

    expect(screen.getByText("Ada Lovelace")).toBeInTheDocument()
    expect(screen.getByText("ada@test.dev")).toBeInTheDocument()
  })

  it("falls back to User and No email", () => {
    setAuth({ user: { name: null, email: null, imageUrl: null } })
    renderPanel()

    expect(screen.getByText("User")).toBeInTheDocument()
    expect(screen.getByText("No email")).toBeInTheDocument()
  })

  // Never render nothing for a loading state: user={null} is what triggers the
  // panel's skeletons.
  it.each([
    ["auth is loading", { isLoaded: false }],
    ["loaded but signed out", { user: null }],
  ])("renders the skeleton when %s", (_, overrides) => {
    setAuth(overrides)
    renderPanel()

    expect(document.querySelector('[data-slot="skeleton"]')).not.toBeNull()
    expect(screen.queryByText("Ada Lovelace")).not.toBeInTheDocument()
  })

  it("opens Clerk's profile from Account", async () => {
    renderPanel()
    await pick(/Account/)

    expect(mocks.clerk.openUserProfile).toHaveBeenCalledOnce()
  })

  it("signs out through @app/auth, never Clerk directly", async () => {
    renderPanel()
    await pick(/Log out/)

    expect(mocks.signOut).toHaveBeenCalledOnce()
    expect(mocks.clerk.signOut).not.toHaveBeenCalled()
  })

  // Once Clerk has tried to sign out, the panel is a skeleton with no menu, so
  // the toast is the only way left to try again.
  it("says so when signing out fails, and offers another try", async () => {
    const logged = vi.spyOn(console, "error").mockImplementation(() => {})
    const error = new Error("offline")
    mocks.signOut.mockRejectedValueOnce(error)
    render(<Toaster />)
    renderPanel()
    await pick(/Log out/)

    expect(await screen.findByText(/still signed in/)).toBeInTheDocument()
    expect(logged).toHaveBeenCalledWith("Sign-out failed", error)
    logged.mockRestore()
    await userEvent.click(screen.getByRole("button", { name: "Try again" }))
    expect(mocks.signOut).toHaveBeenCalledTimes(2)
  })
})
