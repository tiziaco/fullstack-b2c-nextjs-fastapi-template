"use client"

import Link from "next/link"
import { usePathname } from "next/navigation"
import { Collapsible, CollapsibleContent } from "@app/ui/collapsible"
import {
  SidebarGroup,
  SidebarMenu,
  SidebarMenuButton,
  SidebarMenuItem,
  SidebarMenuSub,
  SidebarMenuSubButton,
  SidebarMenuSubItem,
} from "@app/ui/sidebar"
import type { NavItem } from "@app/core/types/nav"

/** An entry is active on its own page and on any page under it: /reports/<id> lights Reports. */
export function isActivePath(pathname: string, url: string): boolean {
  return pathname === url || pathname.startsWith(`${url}/`)
}

export function MenuNavigator({ items }: { items: NavItem[] }) {
  const pathname = usePathname() || "/"

  return (
    <SidebarGroup>
      <SidebarMenu className="gap-0.5">
        {items.map((item) => {
          const isActive = isActivePath(pathname, item.url)
          const hasItems = item.items && item.items.length > 0

          if (hasItems) {
            return (
              <Collapsible key={item.title} className="group/collapsible">
                <SidebarMenuItem>
                  <div className="relative flex items-center w-full">
                    <SidebarMenuButton
                      size="md"
                      tooltip={item.title}
                      isActive={isActive}
                    >
                      <Link
                        href={item.url}
                        className={`flex items-center gap-2 w-full ${isActive ? "font-medium" : ""}`}
                        aria-current={isActive ? "page" : undefined}
                      >
                        {item.icon && <item.icon />}
                        <span>{item.title}</span>
                      </Link>
                    </SidebarMenuButton>
                  </div>
                  {item.items?.length ? (
                    <CollapsibleContent>
                      <SidebarMenuSub>
                        {item.items.map((subItem) => {
                          const isSubActive = isActivePath(
                            pathname,
                            subItem.url,
                          )
                          return (
                            <SidebarMenuSubItem key={subItem.title}>
                              <SidebarMenuSubButton isActive={isSubActive}>
                                <Link href={subItem.url}>{subItem.title}</Link>
                              </SidebarMenuSubButton>
                            </SidebarMenuSubItem>
                          )
                        })}
                      </SidebarMenuSub>
                    </CollapsibleContent>
                  ) : null}
                </SidebarMenuItem>
              </Collapsible>
            )
          }

          return (
            <SidebarMenuItem key={item.title}>
              <SidebarMenuButton
                size="md"
                tooltip={item.title}
                isActive={isActive}
              >
                <Link
                  href={item.url}
                  className={`flex items-center gap-2 w-full ${isActive ? "font-medium" : ""}`}
                  aria-current={isActive ? "page" : undefined}
                >
                  {item.icon && <item.icon />}
                  <span>{item.title}</span>
                </Link>
              </SidebarMenuButton>
            </SidebarMenuItem>
          )
        })}
      </SidebarMenu>
    </SidebarGroup>
  )
}
