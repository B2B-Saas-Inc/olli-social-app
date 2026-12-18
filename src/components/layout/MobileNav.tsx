import { useEffect, useState, type MouseEvent } from 'react'
import { useLocation } from 'react-router-dom'
import * as DialogPrimitive from '@radix-ui/react-dialog'
import { MenuIcon } from '@olli-social/icons/react'
import { Sidebar } from './Sidebar'

/**
 * Below 960px wide (spec 4.2): a bar with a menu button and the brand. The button
 * opens the full sidebar in a panel from the left, which closes on a link, on
 * Escape, on a tap outside it or on its close button.
 */
export function MobileNav({ onAskOlli }: { onAskOlli?: () => void }) {
  const [open, setOpen] = useState(false)
  const { pathname } = useLocation()

  // Navigating from inside the panel (a link, or Settings in the account menu,
  // which opens outside the panel) closes it.
  useEffect(() => {
    setOpen(false)
  }, [pathname])

  // A link to the page already shown does not change the path, so links close it too.
  const closeOnLink = (event: MouseEvent) => {
    if ((event.target as HTMLElement).closest('a[href]')) setOpen(false)
  }

  return (
    <DialogPrimitive.Root open={open} onOpenChange={setOpen}>
      <header className="olli-mobile-bar flex items-center gap-2 border-b border-border-subtle bg-surface-raised px-2 py-1.5">
        <DialogPrimitive.Trigger asChild>
          <button
            type="button"
            aria-label="Open menu"
            className="grid h-11 w-11 place-items-center rounded-lg text-icon-secondary hover:bg-fill-ghost-neutral-hover hover:text-text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus-ring"
          >
            <MenuIcon size={20} aria-hidden />
          </button>
        </DialogPrimitive.Trigger>
        <img src="/logo.png" alt="" className="h-7 w-7 shrink-0" />
        <span className="text-[17px] font-semibold tracking-tight text-text-primary">Olli Social</span>
      </header>

      <DialogPrimitive.Portal>
        <DialogPrimitive.Overlay className="fixed inset-0 z-overlay bg-surface-backdrop data-[state=open]:animate-in data-[state=closed]:animate-out data-[state=closed]:fade-out-0 data-[state=open]:fade-in-0 motion-reduce:animate-none" />
        <DialogPrimitive.Content
          aria-describedby={undefined}
          onClick={closeOnLink}
          className="fixed inset-y-0 start-0 z-overlay flex w-[var(--olli-size-sidebar)] max-w-[85vw] flex-col shadow-lg duration-300 focus:outline-none data-[state=open]:animate-in data-[state=closed]:animate-out data-[state=closed]:slide-out-to-left data-[state=open]:slide-in-from-left motion-reduce:animate-none"
        >
          <DialogPrimitive.Title className="sr-only">Menu</DialogPrimitive.Title>
          <Sidebar
            collapsed={false}
            onClose={() => setOpen(false)}
            onAskOlli={
              onAskOlli &&
              (() => {
                setOpen(false)
                onAskOlli()
              })
            }
            className="flex-1"
          />
        </DialogPrimitive.Content>
      </DialogPrimitive.Portal>
    </DialogPrimitive.Root>
  )
}
