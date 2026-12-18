import { useState } from 'react'
import { ExternalLinkIcon, SmartphoneIcon } from '@olli-social/icons/react'
import { cn } from '@/lib/utils'
import { navRowClass, RailTooltip } from './Sidebar'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { MOBILE_APP_PAGE_URL, mobileAppStores } from '@/utils/mobileApp'

const STORES = mobileAppStores((import.meta as unknown as { env: Record<string, string | undefined> }).env)

/** Sidebar row that points people to the Olli Social app for their phone. */
export function GetMobileAppTile({ collapsed = false }: { collapsed?: boolean }) {
  const [open, setOpen] = useState(false)

  return (
    <li>
      <RailTooltip label="Get the mobile app" collapsed={collapsed}>
        <button type="button" onClick={() => setOpen(true)} className={cn(navRowClass, collapsed && 'justify-center px-0')}>
          <SmartphoneIcon size={16} className="shrink-0 text-icon-secondary" aria-hidden />
          <span className={cn('olli-nav-label', collapsed && 'sr-only')}>Get the mobile app</span>
        </button>
      </RailTooltip>

      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className="max-w-md">
          <DialogHeader>
            <DialogTitle>Take Olli with you</DialogTitle>
            <DialogDescription>
              See what needs you today, finish and schedule drafts, and share your team’s campaign posts from your phone.
              Sign in with the account you use here.
            </DialogDescription>
          </DialogHeader>
          <ul className="space-y-2">
            {STORES.map((store) => (
              <li key={store.id} className="flex items-center justify-between gap-4 rounded-md border p-3">
                <div className="min-w-0">
                  <h3 className="text-sm font-semibold">{store.device}</h3>
                  <p className="text-sm text-muted-foreground">{store.url ? `On the ${store.name}` : 'Coming soon'}</p>
                </div>
                {store.url && (
                  <Button asChild variant="outline" size="sm" className="shrink-0">
                    <a href={store.url} target="_blank" rel="noreferrer">
                      {store.name} <ExternalLinkIcon size={14} className="ml-1" aria-hidden />
                      <span className="sr-only">(opens in a new tab)</span>
                    </a>
                  </Button>
                )}
              </li>
            ))}
          </ul>
          <p className="text-xs text-muted-foreground">
            {STORES.some((store) => store.url)
              ? 'Or search for “Olli Social” in your phone’s app store. '
              : 'The store links appear here as soon as each store lists the app. '}
            <a href={MOBILE_APP_PAGE_URL} target="_blank" rel="noreferrer" className="text-primary underline">
              More about the app
            </a>
          </p>
        </DialogContent>
      </Dialog>
    </li>
  )
}
