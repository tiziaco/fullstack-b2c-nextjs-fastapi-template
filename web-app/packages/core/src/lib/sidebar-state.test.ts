import { describe, expect, it } from "vitest"

import { isSidebarOpen } from "./sidebar-state"

describe("isSidebarOpen", () => {
  it("starts expanded on a first visit, with no cookie", () => {
    expect(isSidebarOpen(undefined)).toBe(true)
  })

  it("restores a collapsed sidebar", () => {
    expect(isSidebarOpen("false")).toBe(false)
  })

  it("restores an expanded sidebar", () => {
    expect(isSidebarOpen("true")).toBe(true)
  })
})
