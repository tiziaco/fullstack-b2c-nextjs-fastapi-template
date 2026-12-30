import { NextRequest, type NextResponse } from "next/server"
import { beforeEach, describe, expect, it, vi } from "vitest"

import proxy from "./proxy"

// clerkMiddleware is mocked down to the handler it wraps: which paths are
// protected, and what the browser may keep of them, is what is under test.
const auth = vi.hoisted(() => ({ protect: vi.fn(async () => {}) }))
vi.mock("@clerk/nextjs/server", () => ({
  clerkMiddleware: (handler: (a: unknown, req: unknown) => unknown) => {
    return (req: unknown) => handler(auth, req)
  },
}))

type Handler = (req: NextRequest) => Promise<NextResponse | undefined>

function visit(path: string) {
  return (proxy as unknown as Handler)(
    new NextRequest(new URL(path, "http://localhost:3000")),
  )
}

beforeEach(() => {
  auth.protect.mockReset()
  auth.protect.mockResolvedValue(undefined)
})

describe("proxy", () => {
  // Without no-store, Back after signing out can restore the previous user's
  // page from the browser's back/forward cache.
  it("protects a page and tells the browser not to keep it", async () => {
    const response = await visit("/home")

    expect(auth.protect).toHaveBeenCalledOnce()
    expect(response?.headers.get("cache-control")).toBe("private, no-store")
  })

  it("leaves a signed-out visitor to Clerk's redirect", async () => {
    auth.protect.mockRejectedValue(new Error("NEXT_REDIRECT"))

    await expect(visit("/home")).rejects.toThrow("NEXT_REDIRECT")
  })

  it.each(["/sign-in", "/sign-in/factor-one", "/sign-up"])(
    "lets anyone reach %s",
    async (path) => {
      expect(await visit(path)).toBeUndefined()
      expect(auth.protect).not.toHaveBeenCalled()
    },
  )

  it("sends / to /home without an auth check", async () => {
    const response = await visit("/")

    expect(response?.headers.get("location")).toBe("http://localhost:3000/home")
    expect(auth.protect).not.toHaveBeenCalled()
  })
})
