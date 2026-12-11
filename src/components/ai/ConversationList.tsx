import { useState } from 'react'
import { useAvatarConversations, useDeleteAvatarConversation } from '@/hooks/useAvatarChat'
import { Button } from '@/components/ui/button'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Skeleton } from '@/components/ui/skeleton'
import { MessageSquarePlus, Trash2, MessageCircle, AlertCircle, RefreshCw } from 'lucide-react'
import { cn } from '@/lib/utils'
import type { AvatarConversation } from '@/types'

interface ConversationListProps {
  activeConversationId: string | null
  onSelectConversation: (conversationId: string) => void
  onNewConversation: () => void
  onConversationDeleted?: (conversationId: string) => void
}

function formatRelativeDate(dateString: string): string {
  const date = new Date(dateString)
  const now = new Date()
  const diffMs = now.getTime() - date.getTime()
  const diffMins = Math.floor(diffMs / 60000)
  const diffHours = Math.floor(diffMins / 60)
  const diffDays = Math.floor(diffHours / 24)

  if (diffMins < 1) return 'Just now'
  if (diffMins < 60) return `${diffMins}m ago`
  if (diffHours < 24) return `${diffHours}h ago`
  if (diffDays < 7) return `${diffDays}d ago`
  return date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
}

export function ConversationList({
  activeConversationId,
  onSelectConversation,
  onNewConversation,
  onConversationDeleted,
}: ConversationListProps) {
  const { data, isLoading, isError, refetch, isFetching } = useAvatarConversations()
  const deleteMutation = useDeleteAvatarConversation()
  const [deleteTarget, setDeleteTarget] = useState<AvatarConversation | null>(null)

  const conversations = data?.conversations || []

  const handleDelete = () => {
    if (deleteTarget) {
      const deletedId = deleteTarget.id
      deleteMutation.mutate(deletedId, {
        onSuccess: () => {
          setDeleteTarget(null)
          onConversationDeleted?.(deletedId)
        },
      })
    }
  }

  return (
    <div className="flex flex-col h-full">
      {/* Header */}
      <div className="px-3 py-3 border-b">
        <Button
          onClick={onNewConversation}
          size="sm"
          className="w-full gap-1.5"
        >
          <MessageSquarePlus className="h-3.5 w-3.5" />
          New Conversation
        </Button>
      </div>

      {/* Conversation List */}
      <div className="flex-1 overflow-y-auto">
        {isLoading ? (
          <div className="space-y-1 p-2">
            {Array.from({ length: 5 }).map((_, i) => (
              <div key={i} className="p-3 space-y-2">
                <Skeleton className="h-4 w-32" />
                <Skeleton className="h-3 w-20" />
              </div>
            ))}
          </div>
        ) : isError ? (
          <div className="flex flex-col items-center justify-center py-12 px-4 text-center">
            <AlertCircle className="h-8 w-8 text-status-negative-text mb-2" />
            <p className="text-xs text-muted-foreground">
              Couldn't load your conversations.
            </p>
            <Button
              variant="outline"
              size="sm"
              className="mt-3 h-7 text-xs"
              onClick={() => refetch()}
              disabled={isFetching}
            >
              <RefreshCw className={cn('h-3 w-3 mr-1', isFetching && 'animate-spin')} />
              Try again
            </Button>
          </div>
        ) : conversations.length === 0 ? (
          <div className="flex flex-col items-center justify-center py-12 px-4 text-center">
            <MessageCircle className="h-8 w-8 text-muted-foreground mb-2" />
            <p className="text-xs text-muted-foreground">
              No conversations yet. Start chatting with Olli!
            </p>
          </div>
        ) : (
          <div className="space-y-0.5 p-1">
            {conversations.map((conv) => (
              <div
                key={conv.id}
                className={cn(
                  'group flex items-center rounded-lg transition-colors',
                  conv.id === activeConversationId
                    ? 'bg-primary/10'
                    : 'hover:bg-muted'
                )}
              >
                <button
                  onClick={() => onSelectConversation(conv.id)}
                  className="flex-1 text-left px-3 py-2.5 min-w-0"
                >
                  <p className="text-sm font-medium text-foreground truncate">
                    {conv.title || 'Untitled conversation'}
                  </p>
                  <p className="text-xs text-muted-foreground mt-0.5">
                    {formatRelativeDate(conv.updated_at)}
                  </p>
                </button>
                <button
                  onClick={(e) => {
                    e.stopPropagation()
                    setDeleteTarget(conv)
                  }}
                  className="p-1.5 mr-2 rounded opacity-0 group-hover:opacity-100 hover:bg-muted-foreground/10 transition-opacity"
                  title="Delete conversation"
                >
                  <Trash2 className="h-3.5 w-3.5 text-muted-foreground" />
                </button>
              </div>
            ))}
          </div>
        )}
      </div>

      {/* Delete Confirmation */}
      <ConfirmDialog
        open={!!deleteTarget}
        onOpenChange={(open) => !open && setDeleteTarget(null)}
        title="Delete Conversation"
        description={`Are you sure you want to delete "${deleteTarget?.title || 'this conversation'}"? This action cannot be undone.`}
        confirmLabel="Delete"
        variant="destructive"
        onConfirm={handleDelete}
        loading={deleteMutation.isPending}
      />
    </div>
  )
}
