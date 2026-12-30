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
  useSidebar,
} from "@app/ui/sidebar"
import type { NavItem } from "@app/core/types/nav"

/** An entry is active on its own page and on any page under it: /reports/<id> lights Reports. */
export function isActivePath(pathname: string, url: string): boolean {
  return pathname === url || pathname.startsWith(`${url}/`)
}

/** The most specific entry covering the path: /admin/users lights Users, not also /admin. */
function findActiveUrl(
  pathname: string,
  entries: { url: string }[],
): string | undefined {
  return entries
    .map((entry) => entry.url)
    .filter((url) => isActivePath(pathname, url))
    .sort((a, b) => b.length - a.length)[0]
}

export function MenuNavigator({ items }: { items: NavItem[] }) {
  const pathname = usePathname() || "/"
  const activeUrl = findActiveUrl(pathname, items)
  const { setOpenMobile } = useSidebar()

  // The layout stays mounted across navigation, so on phones the sheet would
  // stay open over the new page.
  const closeSheet = () => setOpenMobile(false)

  return (
    <SidebarGroup>
      <SidebarMenu className="gap-0.5">
        {items.map((item) => {
          const isActive = item.url === activeUrl

          // The row is the link, not a button around one, so all of it navigates.
          const row = (
            <SidebarMenuButton
              size="md"
              tooltip={item.title}
              isActive={isActive}
              // Collapsed, centring would shift the icon 1.5px off the logo's column.
              className="group-data-[collapsible=icon]:justify-start"
              render={
                <Link
                  href={item.url}
                  onClick={closeSheet}
                  aria-current={isActive ? "page" : undefined}
                />
              }
            >
              {item.icon && <item.icon />}
              <span>{item.title}</span>
            </SidebarMenuButton>
          )

          if (item.items?.length) {
            const activeSubUrl = findActiveUrl(pathname, item.items)

            return (
              <Collapsible key={item.title} className="group/collapsible">
                <SidebarMenuItem>
                  {row}
                  <CollapsibleContent>
                    <SidebarMenuSub>
                      {item.items.map((subItem) => (
                        <SidebarMenuSubItem key={subItem.title}>
                          <SidebarMenuSubButton
                            isActive={subItem.url === activeSubUrl}
                            render={
                              <Link href={subItem.url} onClick={closeSheet} />
                            }
                          >
                            <span>{subItem.title}</span>
                          </SidebarMenuSubButton>
                        </SidebarMenuSubItem>
                      ))}
                    </SidebarMenuSub>
                  </CollapsibleContent>
                </SidebarMenuItem>
              </Collapsible>
            )
          }

          return <SidebarMenuItem key={item.title}>{row}</SidebarMenuItem>
        })}
      </SidebarMenu>
    </SidebarGroup>
  )
}
