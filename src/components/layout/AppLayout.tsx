import { useState } from 'react'
import { Outlet, Navigate, useLocation } from 'react-router-dom'
import { useWorkspace } from '@/hooks/useWorkspace'
import { Sidebar } from './Sidebar'
import { Topbar } from './Topbar'
import { TrialBanner } from '@/components/shared/TrialBanner'
import { ImpersonationBanner } from '@/components/shared/ImpersonationBanner'
import { FeatureGate } from '@/components/shared/FeatureGate'
import { RouteErrorBoundary } from '@/components/shared/ErrorBoundary'
import { AvatarChat } from '@/components/ai/AvatarChat'
import { ConversationList } from '@/components/ai/ConversationList'
import { useAvatarChat } from '@/hooks/useAvatarChat'
import { useActivityFeed } from '@/hooks/useActivityFeed'
import { useRealtimeNotifications } from '@/hooks/useRealtimeNotifications'
import { useSubscriptionBlock } from '@/hooks/useSubscriptionBlock'
import { SubscriptionNotice } from '@/components/billing/SubscriptionNotice'
import { Bot, X, MessageSquare } from 'lucide-react'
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
          className="fixed inset-0 bg-black/30 z-40 transition-opacity"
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
          <div className="w-64 bg-white border-l shadow-lg">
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
        <div className="w-96 bg-white border-l shadow-lg flex flex-col">
          {/* Panel Header */}
          <div className="flex items-center justify-between px-4 py-3 border-b bg-white">
            <div className="flex items-center gap-2">
              <button
                onClick={() => setShowHistory(!showHistory)}
                className="p-1.5 rounded hover:bg-muted transition-colors"
                title="Toggle conversation history"
              >
                <MessageSquare className="h-4 w-4 text-muted-foreground" />
              </button>
            </div>
            <button
              onClick={onClose}
              className="p-1.5 rounded hover:bg-muted transition-colors"
            >
              <X className="h-4 w-4 text-muted-foreground" />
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

export function AppLayout() {
  const [isAvatarOpen, setIsAvatarOpen] = useState(false)
  const { workspace, isLoading, hasWorkspaces } = useWorkspace()
  const subscription = useSubscriptionBlock()
  const { pathname } = useLocation()
  const isPageOpen = PAGES_OPEN_WHEN_BLOCKED.includes(pathname.replace(/\/+$/, ''))
  useRealtimeNotifications()
  useActivityFeed()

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
    <div className="flex h-screen overflow-hidden">
      <Sidebar />
      <div className="flex flex-1 flex-col overflow-hidden">
        <ImpersonationBanner />
        {!subscription.isBlocked && <TrialBanner />}
        <Topbar />
        {subscription.isBlocked && isPageOpen && <SubscriptionNotice variant="banner" {...subscription} />}
        <main className="relative flex-1 overflow-y-auto overscroll-y-contain bg-background p-6">
          <RouteErrorBoundary>
            {subscription.isBlocked && !isPageOpen ? (
              <SubscriptionNotice variant="page" {...subscription} />
            ) : (
              <Outlet />
            )}
          </RouteErrorBoundary>
        </main>
      </div>

      {/* Floating "Ask Olli" Button */}
      {!subscription.isBlocked && (
        <FeatureGate feature="avatar_chat">
          <button
            onClick={() => setIsAvatarOpen(true)}
            className={cn(
              'fixed bottom-6 right-6 z-30 flex items-center gap-2 rounded-full bg-primary px-4 py-3 text-white shadow-lg hover:bg-primary/90 transition-all hover:scale-105',
              isAvatarOpen && 'hidden'
            )}
          >
            <Bot className="h-5 w-5" />
            <span className="text-sm font-medium">Ask Olli</span>
          </button>
        </FeatureGate>
      )}

      {/* Avatar Slide-Over */}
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
