import { useState } from 'react'
import { Outlet, Navigate, useLocation } from 'react-router-dom'
import { useWorkspace } from '@/hooks/useWorkspace'
import { Sidebar } from './Sidebar'
import { MobileNav } from './MobileNav'
import { useMediaQuery } from '@/hooks/useMediaQuery'
import { TrialBanner } from '@/components/shared/TrialBanner'
import { ImpersonationBanner } from '@/components/shared/ImpersonationBanner'
import { FeatureGate } from '@/components/shared/FeatureGate'
import { useFeatureEnabled } from '@/hooks/usePlanFeatures'
import { useUiPreferences } from '@/hooks/useUiPreferences'
import './shell.css'
import { RouteErrorBoundary } from '@/components/shared/ErrorBoundary'
import { AvatarChat } from '@/components/ai/AvatarChat'
import { ConversationList } from '@/components/ai/ConversationList'
import { useAvatarChat } from '@/hooks/useAvatarChat'
import { useActivityFeed } from '@/hooks/useActivityFeed'
import { useAnalyticsContext } from '@/hooks/useAnalyticsContext'
import { useRealtimeNotifications } from '@/hooks/useRealtimeNotifications'
import { useSubscriptionBlock } from '@/hooks/useSubscriptionBlock'
import { SubscriptionNotice } from '@/components/billing/SubscriptionNotice'
import { XIcon, MessageSquareIcon } from '@olli-social/icons/react'
import { cn } from '@/lib/utils'

function AvatarSlideOver({
  isOpen,
  onClose,
}: {
  isOpen: boolean
  onClose: () => void
}) {
  const chatState = useAvatarChat()
  const { conversationId, loadConversation, startNewConversation, handleConversationDeleted } = chatState
  const [showHistory, setShowHistory] = useState(false)

  return (
    <>
      {/* Backdrop */}
      {isOpen && (
        <div
          className="fixed inset-0 bg-surface-backdrop/30 z-40 transition-opacity"
          onClick={onClose}
        />
      )}

      {/* Slide-over Panel */}
      <div
        className={cn(
          'fixed inset-y-0 right-0 z-50 flex transition-transform duration-300 ease-in-out',
          isOpen ? 'translate-x-0' : 'translate-x-full'
        )}
      >
        {/* Conversation History Sidebar (optional) */}
        {showHistory && (
          <div className="w-64 bg-surface-raised border-l shadow-lg">
            <ConversationList
              activeConversationId={conversationId}
              onSelectConversation={(id) => {
                loadConversation(id)
                setShowHistory(false)
              }}
              onNewConversation={() => {
                startNewConversation()
                setShowHistory(false)
              }}
              onConversationDeleted={handleConversationDeleted}
            />
          </div>
        )}

        {/* Main Chat Panel */}
        <div className="w-96 bg-surface-raised border-l shadow-lg flex flex-col">
          {/* Panel Header */}
          <div className="flex items-center justify-between px-4 py-3 border-b bg-surface-raised">
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => setShowHistory(!showHistory)}
                className="p-1.5 rounded hover:bg-muted transition-colors"
                title="Toggle conversation history"
                aria-label="Conversation history"
                aria-pressed={showHistory}
              >
                <MessageSquareIcon className="text-muted-foreground" aria-hidden />
              </button>
            </div>
            <button
              type="button"
              onClick={onClose}
              className="p-1.5 rounded hover:bg-muted transition-colors"
              aria-label="Close Ask Olli"
            >
              <XIcon className="text-muted-foreground" aria-hidden />
            </button>
          </div>

          {/* Chat Content */}
          <div className="flex-1 overflow-hidden">
            <AvatarChat chatState={chatState} active={isOpen} />
          </div>
        </div>
      </div>
    </>
  )
}

// Pages that still work when the API refuses the workspace for its subscription.
const PAGES_OPEN_WHEN_BLOCKED = ['/billing', '/help', '/support', '/settings']

// The Calendar uses the full width; other pages stop at 1,200px (1,400px with the
// sidebar collapsed).
const FULL_WIDTH_PAGES = ['/calendar']

export function AppLayout() {
  const [isAvatarOpen, setIsAvatarOpen] = useState(false)
  const { workspace, workspaceSlug, isLoading, hasWorkspaces } = useWorkspace()
  const subscription = useSubscriptionBlock()
  const { pathname } = useLocation()
  const { sidebarCollapsed, setSidebarCollapsed } = useUiPreferences()
  // Matches the breakpoint in shell.css.
  const narrow = useMediaQuery('(max-width: 959.98px)')
  const avatarEnabled = useFeatureEnabled(workspaceSlug, 'avatar_chat')
  const cleanPath = pathname.replace(/\/+$/, '')
  const isPageOpen = PAGES_OPEN_WHEN_BLOCKED.includes(cleanPath)
  const fullWidth = FULL_WIDTH_PAGES.some((page) => cleanPath === page || cleanPath.startsWith(`${page}/`))
  const askOlli = avatarEnabled && !subscription.isBlocked ? () => setIsAvatarOpen(true) : undefined
  useRealtimeNotifications()
  useActivityFeed()
  useAnalyticsContext()

  // Still resolving workspaces — show nothing until we know for sure.
  if (isLoading) {
    return null
  }

  // No workspace available — redirect to onboarding.
  // hasWorkspaces is derived from query data to avoid Zustand sync lag.
  if (!workspace && !hasWorkspaces) {
    return <Navigate to="/onboarding" replace />
  }

  return (
    <div className="olli-shell" data-sidebar-collapsed={sidebarCollapsed || undefined}>
      {narrow ? (
        <MobileNav onAskOlli={askOlli} />
      ) : (
        <Sidebar
          collapsed={sidebarCollapsed}
          onToggle={() => setSidebarCollapsed(!sidebarCollapsed)}
          onAskOlli={askOlli}
        />
      )}
      <div className="flex min-w-0 flex-col overflow-hidden">
        <ImpersonationBanner />
        {!subscription.isBlocked && <TrialBanner />}
        {subscription.isBlocked && isPageOpen && <SubscriptionNotice variant="banner" {...subscription} />}
        <main className="relative min-w-0 flex-1 overflow-y-auto overscroll-y-contain bg-background">
          <div className="olli-page" data-full-width={fullWidth || undefined}>
            <RouteErrorBoundary>
              {subscription.isBlocked && !isPageOpen ? (
                <SubscriptionNotice variant="page" {...subscription} />
              ) : (
                <Outlet />
              )}
            </RouteErrorBoundary>
          </div>
        </main>
      </div>

      {/* Ask Olli opens from the sidebar; the floating button covered table figures. */}
      {!subscription.isBlocked && (
        <FeatureGate feature="avatar_chat">
          <AvatarSlideOver
            isOpen={isAvatarOpen}
            onClose={() => setIsAvatarOpen(false)}
          />
        </FeatureGate>
      )}
    </div>
  )
}
