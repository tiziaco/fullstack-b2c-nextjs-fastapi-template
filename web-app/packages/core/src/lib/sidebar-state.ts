/** The cookie SidebarProvider writes on every toggle, and the dashboard layouts read on load. */
export const SIDEBAR_COOKIE_NAME = "sidebar_state"

/** Open unless the cookie says "false", so a first visit starts expanded. */
export function isSidebarOpen(cookieValue: string | undefined): boolean {
  return cookieValue !== "false"
}
