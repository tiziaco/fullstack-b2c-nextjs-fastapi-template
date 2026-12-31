import { render, screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { SidebarProvider, SidebarTrigger } from "@app/ui/sidebar"
import { afterEach, describe, expect, it, vi } from "vitest"

import { AppSidebar } from "./app-sidebar"

// vitest.setup.ts stubs matchMedia to false, so the desktop sidebar renders.
function renderSidebar() {
  render(
    <AppSidebar
      items={[]}
      logoSrc="/images/logo-small.png"
      logoText="Template App"
    />,
    { wrapper: SidebarProvider },
  )
}

function sidebarState() {
  return document
    .querySelector('[data-slot="sidebar"]')
    ?.getAttribute("data-state")
}

describe("AppSidebar toggle", () => {
  it("collapses and expands the sidebar", async () => {
    renderSidebar()

    await userEvent.click(
      screen.getByRole("button", { name: "Collapse sidebar" }),
    )
    expect(sidebarState()).toBe("collapsed")

    await userEvent.click(
      screen.getByRole("button", { name: "Expand sidebar" }),
    )
    expect(sidebarState()).toBe("expanded")
  })

  it("follows the keyboard shortcut", async () => {
    renderSidebar()

    await userEvent.keyboard("{Control>}b{/Control}")

    expect(sidebarState()).toBe("collapsed")
    expect(
      screen.getByRole("button", { name: "Expand sidebar" }),
    ).toBeInTheDocument()
  })

  // data-hovered swaps the logo mark for the button. The click that collapses
  // leaves the pointer where it was, so it must not count as pointing at the mark.
  it("does not count as hovered after the click that collapses", async () => {
    renderSidebar()
    const toggle = screen.getByRole("button", { name: "Collapse sidebar" })

    await userEvent.hover(toggle)
    expect(toggle).toHaveAttribute("data-hovered")

    await userEvent.click(toggle)
    expect(sidebarState()).toBe("collapsed")
    expect(toggle).not.toHaveAttribute("data-hovered")

    await userEvent.unhover(toggle)
    await userEvent.hover(toggle)
    expect(toggle).toHaveAttribute("data-hovered")
  })

  it("is reachable with Tab", async () => {
    renderSidebar()

    await userEvent.tab()

    expect(
      screen.getByRole("button", { name: "Collapse sidebar" }),
    ).toHaveFocus()
  })
})

describe("AppSidebar on a phone", () => {
  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it("closes the sheet when a nav link is followed", async () => {
    // useIsMobile reads innerWidth; matchMedia only tells it when to re-read.
    vi.stubGlobal("innerWidth", 390)
    render(
      <SidebarProvider>
        <AppSidebar
          items={[{ title: "Reports", url: "#reports" }]}
          logoSrc="/images/logo-small.png"
          logoText="Template App"
        />
        <SidebarTrigger />
      </SidebarProvider>,
    )

    await userEvent.click(
      screen.getByRole("button", { name: "Toggle Sidebar" }),
    )
    await userEvent.click(await screen.findByRole("link", { name: "Reports" }))

    await waitFor(() =>
      expect(screen.queryByRole("dialog")).not.toBeInTheDocument(),
    )
  })
})
