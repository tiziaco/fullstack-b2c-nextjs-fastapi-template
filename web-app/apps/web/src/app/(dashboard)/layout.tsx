import { cookies } from "next/headers"
import { AppSidebar } from "@app/components/layout/app-sidebar"
import { SIDEBAR_COOKIE_NAME, isSidebarOpen } from "@app/core/lib/sidebar-state"
import {
  SidebarInset,
  SidebarProvider,
  SidebarMenuButton,
  SidebarTrigger,
} from "@app/ui/sidebar"
import { HUB_NAV } from "@/lib/hub-nav"
import {
  SettingsDialog,
  type SettingsTab,
} from "@app/components/settings/settings-dialog"
import { GeneralSettings } from "@/components/settings/general-settings"
import { ServerHealthIndicator } from "@/components/settings/server-status"
import { ClerkUserPanel } from "@/components/layout/clerk-user-panel"
import { QueryProvider } from "@/providers/query-provider"
import { Settings, Cog } from "lucide-react"

const SETTINGS_TABS: SettingsTab[] = [
  {
    id: "general",
    label: "General",
    icon: <Settings className="w-5 h-5" />,
    content: <GeneralSettings />,
  },
]

export default async function HubLayout({
  children,
}: {
  children: React.ReactNode
}) {
  // The sidebar writes its state to a cookie on every toggle; reading it here
  // renders a collapsed sidebar collapsed, with no flash of the expanded one.
  const sidebarOpen = isSidebarOpen(
    (await cookies()).get(SIDEBAR_COOKIE_NAME)?.value,
  )

  return (
    // The cache lives here, not at the root, so its lifetime is the signed-in
    // shell's: leaving this group unmounts the provider and drops the previous
    // user's data with it. Nothing outside the group reads the API.
    <QueryProvider>
      <SidebarProvider defaultOpen={sidebarOpen}>
        <AppSidebar
          items={HUB_NAV}
          logoSrc="/images/logo-small.png"
          logoAlt="Template App"
          logoText="Template App"
          settingsSlot={
            <SettingsDialog
              tabs={SETTINGS_TABS}
              trigger={
                <SidebarMenuButton
                  size="md"
                  tooltip="Settings"
                  className="cursor-pointer"
                >
                  <Cog />
                  <span>Settings</span>
                </SidebarMenuButton>
              }
              footerSlot={<ServerHealthIndicator />}
            />
          }
          userSlot={<ClerkUserPanel />}
        />
        <SidebarTrigger
          size="icon"
          className="text-muted-foreground hover:text-foreground hover:bg-transparent cursor-pointer md:hidden"
        />
        <SidebarInset className="flex flex-col overflow-hidden">
          <div className="flex-1 overflow-auto min-w-0">{children}</div>
        </SidebarInset>
      </SidebarProvider>
    </QueryProvider>
  )
}
