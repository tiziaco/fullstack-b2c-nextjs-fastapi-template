import { clerkMiddleware } from "@clerk/nextjs/server"
import { NextResponse } from "next/server"

// Every other path needs a signed-in user, so a page missing from this list
// sends visitors to sign-in rather than letting them in.
const PUBLIC_PATHS = ["/sign-in", "/sign-up"]

function isPublicPath(pathname: string): boolean {
  return PUBLIC_PATHS.some(
    (path) => pathname === path || pathname.startsWith(`${path}/`),
  )
}

export default clerkMiddleware(async (auth, req) => {
  // `/` is an alias for `/home`, and the redirect has to happen here rather
  // than in an `app/page.tsx` calling redirect(). A page-level redirect reaches
  // a client-side navigation as a flight-stream error, not an HTTP redirect,
  // and the App Router deadlocks on one during the transition that follows
  // Clerk's setActive() — blank page, URL stuck on `/`, recoverable only by a
  // manual reload. Redirecting before auth.protect() also keeps `/` out of the
  // ?redirect_url= that a bounced visitor carries into sign-in, so they come
  // back to `/home` directly instead of through `/`.
  if (req.nextUrl.pathname === "/") {
    return NextResponse.redirect(new URL("/home", req.url))
  }

  if (isPublicPath(req.nextUrl.pathname)) return

  // An early redirect for signed-out visitors, not the security boundary: that
  // is FastAPI, which checks the token and the role on every request. A page
  // that renders private data itself, a route handler or a server action needs
  // its own check. See "Authentication" in web-app/CLAUDE.md.
  await auth.protect()

  // Back after signing out could otherwise restore this page, with the previous
  // user's data, from the browser's back/forward cache: no request, so nothing
  // here would run. Next.js already sends no-store on pages it renders per
  // request; this covers the static ones.
  const response = NextResponse.next()
  response.headers.set("Cache-Control", "private, no-store")
  return response
})

export const config = {
  matcher: [
    // Skip Next.js internals and all static files, unless found in search params
    "/((?!_next|[^?]*\\.(?:html?|css|js(?!on)|jpe?g|webp|png|gif|svg|ttf|woff2?|ico|csv|docx?|xlsx?|zip|webmanifest)).*)",
    // Always run for API routes
    "/(api|trpc)(.*)",
  ],
}
