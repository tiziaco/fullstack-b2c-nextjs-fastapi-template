"use client"

import { Fragment } from "react"
import { PanelLeftClose, PanelLeftOpen } from "lucide-react"
import { cn } from "@app/core/lib/utils"
import { Button } from "@app/ui/button"
import {
  Sidebar,
  SidebarContent,
  SidebarFooter,
  SidebarFooterMenu,
  SidebarGroup,
  SidebarHeader,
  SidebarMenuItem,
  useSidebar,
} from "@app/ui/sidebar"
import { MenuNavigator } from "./nav-sidebar"
import { CompanyLogo } from "./company-logo"
import type { NavItem } from "@app/core/types/nav"

interface AppSidebarProps extends React.ComponentProps<typeof Sidebar> {
  items: NavItem[]
  logoSrc: string
  logoAlt?: string
  logoText: string
  settingsSlot?: React.ReactNode
  userSlot?: React.ReactNode
}

// In the logo row. Expanded, it sits at the row's right end. Collapsed, it lies over the
// logo mark, unseen until the header is hovered or the button focused, when the open icon
// takes the mark's place. Where nothing can hover (a tablet) it always shows. Not on
// phones: there the sidebar is a sheet, opened by the trigger the dashboard layout renders.
function SidebarToggle() {
  const { state, toggleSidebar } = useSidebar()
  const collapsed = state === "collapsed"

  return (
    <Button
      variant="ghost"
      size="icon-sm"
      aria-label={collapsed ? "Expand sidebar" : "Collapse sidebar"}
      onClick={toggleSidebar}
      className={cn(
        // top-2.5 centres the 28px button on the 32px logo (the header's padding is 8px).
        "absolute top-2.5 z-20 hidden cursor-pointer text-sidebar-foreground/70 hover:bg-sidebar-accent hover:text-sidebar-foreground md:flex",
        collapsed
          ? // On the mark's place, which CompanyLogo hides while this shows.
            "left-4 opacity-0 group-hover/header:opacity-100 focus-visible:opacity-100 [@media(hover:none)]:opacity-100"
          : "right-2",
      )}
    >
      {collapsed ? (
        <PanelLeftOpen className="size-4.5" />
      ) : (
        <PanelLeftClose className="size-4.5" />
      )}
    </Button>
  )
}

export function AppSidebar({
  items,
  logoSrc,
  logoAlt,
  logoText,
  settingsSlot,
  userSlot,
  ...props
}: AppSidebarProps) {
  return (
    <Sidebar collapsible="icon" {...props}>
      <SidebarHeader className="group/header relative">
        <SidebarToggle />
        <CompanyLogo src={logoSrc} alt={logoAlt} text={logoText} />
      </SidebarHeader>
      <SidebarContent>
        <MenuNavigator items={items} />
      </SidebarContent>
      <SidebarFooter>
        <SidebarGroup>
          <SidebarFooterMenu>
            {settingsSlot && <SidebarMenuItem>{settingsSlot}</SidebarMenuItem>}
            {/* Built in a Server Component, the slot reaches React as an
                unkeyed list child and draws a key warning; the Fragment keys it. */}
            <Fragment key="user">{userSlot}</Fragment>
          </SidebarFooterMenu>
        </SidebarGroup>
      </SidebarFooter>
    </Sidebar>
  )
}
