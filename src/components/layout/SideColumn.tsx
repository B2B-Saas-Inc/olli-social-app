import type { ReactNode } from 'react'
import { PanelRightCloseIcon, PanelRightOpenIcon } from '@olli-social/icons/react'
import type { SideColumnPage } from '@/api/preferences'
import { useUiPreferences } from '@/hooks/useUiPreferences'
import { cn } from '@/lib/utils'
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from '@/components/ui/tooltip'

// Spec 4.3: an icon button at the left of a page's header actions hides or shows
// the page's right-hand column. The choice is saved per person and per page.
export function SideColumnToggle({ page }: { page: SideColumnPage }) {
  const { isSideColumnHidden, setSideColumnHidden } = useUiPreferences()
  const hidden = isSideColumnHidden(page)
  const label = hidden ? 'Show side column' : 'Hide side column'
  const Icon = hidden ? PanelRightOpenIcon : PanelRightCloseIcon

  return (
    <TooltipProvider delayDuration={300}>
      <Tooltip>
        <TooltipTrigger asChild>
          <button
            type="button"
            className="olli-side-toggle max-[960px]:hidden inline-flex h-9 w-9 shrink-0 items-center justify-center rounded-md border border-border-default text-text-secondary transition-colors hover:bg-surface-muted hover:text-text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
            aria-pressed={hidden}
            aria-label={label}
            onClick={() => setSideColumnHidden(page, !hidden)}
          >
            <Icon size={18} />
          </button>
        </TooltipTrigger>
        <TooltipContent className="z-floating">{label}</TooltipContent>
      </Tooltip>
    </TooltipProvider>
  )
}

interface SideColumnLayoutProps {
  page: SideColumnPage
  side: ReactNode
  children: ReactNode
  className?: string
  sideLabel?: string
}

// Main column and side column in the golden ratio. Hidden, the main column takes
// the full width. Below 960px the side column stacks under the main one.
export function SideColumnLayout({ page, side, children, className, sideLabel }: SideColumnLayoutProps) {
  const { isSideColumnHidden } = useUiPreferences()
  const hidden = isSideColumnHidden(page)

  return (
    <div className={cn('olli-split', className)} data-side-hidden={hidden || undefined}>
      <div className="olli-split-main">{children}</div>
      {!hidden && (
        <aside className="olli-split-side" aria-label={sideLabel}>
          {side}
        </aside>
      )}
    </div>
  )
}
