import { render, screen } from "@testing-library/react"
import { SidebarProvider } from "@app/ui/sidebar"
import { describe, expect, it } from "vitest"

import { CompanyLogo } from "./company-logo"

describe("CompanyLogo", () => {
  // The text hides when the sidebar collapses through a Tailwind class, which
  // jsdom does not apply; that half is checked in the browser.
  it("shows the mark and the text", () => {
    render(
      <CompanyLogo
        src="/images/logo-small.png"
        alt="Template logo"
        text="Template App"
      />,
      { wrapper: SidebarProvider },
    )

    expect(
      screen.getByRole("img", { name: "Template logo" }),
    ).toBeInTheDocument()
    expect(screen.getByText("Template App")).toBeInTheDocument()
  })
})
