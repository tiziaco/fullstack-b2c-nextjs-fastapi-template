import Image from "next/image"
import { SidebarMenu, SidebarMenuItem } from "@app/ui/sidebar"

interface CompanyLogoProps {
  src: string
  alt?: string
  text: string
}

export function CompanyLogo({ src, alt = "Logo", text }: CompanyLogoProps) {
  return (
    <SidebarMenu className="mb-10">
      <SidebarMenuItem>
        {/* pr-8 keeps a long name clear of the sidebar toggle. */}
        <div className="flex items-center gap-0.5 overflow-hidden pr-8 group-data-[collapsible=icon]:pr-0">
          {/* The 44px box is centred on the nav icons' column, in both the expanded
              and the 4rem collapsed sidebar. object-contain fits a mark of any
              shape inside it. */}
          <Image
            src={src}
            alt={alt}
            width={44}
            height={32}
            // Collapsed, the sidebar toggle (in AppSidebar's group/header) takes the
            // mark's place while it is hovered or has keyboard focus, or when the device
            // cannot hover.
            className="h-8 w-11 max-w-none shrink-0 object-contain group-data-[collapsible=icon]:group-has-[button[data-hovered]]/header:invisible group-data-[collapsible=icon]:group-has-[button:focus-visible]/header:invisible [@media(hover:none)]:group-data-[collapsible=icon]:invisible"
          />
          <span className="truncate text-sm font-bold tracking-widest text-brand group-data-[collapsible=icon]:hidden">
            {text}
          </span>
        </div>
      </SidebarMenuItem>
    </SidebarMenu>
  )
}
