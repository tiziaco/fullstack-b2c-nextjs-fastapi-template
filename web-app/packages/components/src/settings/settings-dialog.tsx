"use client"

import type React from "react"
import { useState } from "react"
import {
  Dialog,
  DialogContent,
  DialogTrigger,
  DialogTitle,
} from "@app/ui/dialog"
import { Button } from "@app/ui/button"
import { Separator } from "@app/ui/separator"
import { Cog } from "lucide-react"
import {
  Sidebar,
  SidebarContent,
  SidebarFooter,
  SidebarMenu,
  SidebarMenuButton,
  SidebarMenuItem,
} from "@app/ui/sidebar"

export interface SettingsTab {
  id: string
  label: string
  icon: React.ReactNode
  content: React.ReactNode
}

interface SettingsDialogProps {
  tabs: SettingsTab[]
  trigger?: React.ReactElement
  footerSlot?: React.ReactNode
}

export function SettingsDialog({
  tabs,
  trigger,
  footerSlot,
}: SettingsDialogProps) {
  const [activeTab, setActiveTab] = useState(tabs[0]?.id ?? "")
  const active = tabs.find((t) => t.id === activeTab)

  return (
    <Dialog>
      <DialogTrigger
        render={
          trigger ?? (
            <Button
              variant="ghost"
              size="default"
              className="w-full justify-start"
            >
              <Cog />
              <span>Settings</span>
            </Button>
          )
        }
      />
      <DialogContent className="h-[min(31.25rem,calc(100dvh-2rem))] p-0 gap-0 overflow-hidden sm:max-w-[min(42rem,calc(100%-2rem))]">
        <div className="flex h-full min-h-0 min-w-0 max-sm:flex-col">
          {/* Below sm the rail is a row of tabs; its right padding clears the
              close button. */}
          <Sidebar
            collapsible="none"
            className="w-50 border-r flex flex-col max-sm:h-auto max-sm:w-full max-sm:border-r-0 max-sm:border-b max-sm:pr-12"
          >
            <SidebarContent className="p-3 mt-10 flex-1 max-sm:mt-0">
              <SidebarMenu className="max-sm:flex-row">
                {tabs.map((tab) => (
                  <SidebarMenuItem key={tab.id} className="max-sm:shrink-0">
                    <SidebarMenuButton
                      isActive={activeTab === tab.id}
                      onClick={() => setActiveTab(tab.id)}
                    >
                      {tab.icon}
                      {tab.label}
                    </SidebarMenuButton>
                  </SidebarMenuItem>
                ))}
              </SidebarMenu>
            </SidebarContent>
            {footerSlot && (
              <SidebarFooter className="max-sm:hidden">
                {footerSlot}
              </SidebarFooter>
            )}
          </Sidebar>
          <div className="flex-1 flex flex-col overflow-hidden">
            <div className="overflow-y-auto flex-1">
              <div className="p-6 pt-3">
                <DialogTitle className="text-2xl mb-2 font-semibold capitalize">
                  {active?.label ?? ""}
                </DialogTitle>
                <Separator className="mb-6" />
                {active?.content}
              </div>
            </div>
          </div>
        </div>
      </DialogContent>
    </Dialog>
  )
}
