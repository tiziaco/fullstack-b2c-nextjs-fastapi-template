import { render, screen } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { SidebarProvider } from "@app/ui/sidebar"
import { describe, expect, it } from "vitest"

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

  it("is reachable with Tab", async () => {
    renderSidebar()

    await userEvent.tab()

    expect(
      screen.getByRole("button", { name: "Collapse sidebar" }),
    ).toHaveFocus()
  })
})
