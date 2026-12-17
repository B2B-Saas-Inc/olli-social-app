import { useState, useCallback, useRef, useEffect } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { CompanyInbox } from './CompanyInbox'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Skeleton } from '@/components/ui/skeleton'
import { Badge } from '@/components/ui/badge'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { useConversations, useConversation, useReplyToConversation } from '@/hooks/useInbox'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useActionCable } from '@/hooks/useActionCable'
import { getInitials } from '@/lib/utils'
import { Inbox, Send, LinkIcon } from 'lucide-react'
import type { Conversation, Message } from '@/types'

function ConversationListSkeleton() {
  return (
    <div className="space-y-1 p-2">
      {Array.from({ length: 6 }).map((_, i) => (
        <div key={i} className="flex items-center gap-3 rounded-lg p-3">
          <Skeleton className="h-10 w-10 rounded-full" />
          <div className="flex-1 space-y-2">
            <Skeleton className="h-4 w-24" />
            <Skeleton className="h-3 w-40" />
          </div>
          <Skeleton className="h-3 w-12" />
        </div>
      ))}
    </div>
  )
}

function MessageThreadSkeleton() {
  return (
    <div className="space-y-4 p-4">
      {Array.from({ length: 5 }).map((_, i) => (
        <div key={i} className={`flex gap-3 ${i % 2 === 0 ? '' : 'flex-row-reverse'}`}>
          <Skeleton className="h-8 w-8 rounded-full flex-shrink-0" />
          <div className={`space-y-1 ${i % 2 === 0 ? '' : 'items-end'}`}>
            <Skeleton className="h-16 w-64 rounded-lg" />
            <Skeleton className="h-3 w-16" />
          </div>
        </div>
      ))}
    </div>
  )
}

interface ConversationItemProps {
  conversation: Conversation
  isActive: boolean
  onClick: () => void
}

function ConversationItem({ conversation, isActive, onClick }: ConversationItemProps) {
  const participantName = conversation.participants[0]?.name || 'Unknown'
  const avatarUrl = conversation.participants[0]?.avatar_url

  return (
    <button
      onClick={onClick}
      className={`w-full flex items-center gap-3 rounded-lg p-3 text-left transition-colors ${
        isActive
          ? 'bg-primary/10 border border-primary/20'
          : 'hover:bg-muted'
      }`}
    >
      <Avatar className="h-10 w-10 flex-shrink-0">
        <AvatarImage src={avatarUrl || undefined} alt={participantName} />
        <AvatarFallback className="text-xs">{getInitials(participantName)}</AvatarFallback>
      </Avatar>
      <div className="flex-1 min-w-0">
        <div className="flex items-center justify-between">
          <span className="text-sm font-medium text-foreground truncate">{participantName}</span>
          <span className="text-xs text-muted-foreground flex-shrink-0">
            {formatRelativeTime(conversation.last_message_at)}
          </span>
        </div>
        <p className="text-xs text-muted-foreground truncate mt-0.5">
          {conversation.last_message}
        </p>
      </div>
      {conversation.unread_count > 0 && (
        <Badge variant="default" className="h-5 w-5 p-0 flex items-center justify-center text-xs rounded-full flex-shrink-0">
          {conversation.unread_count}
        </Badge>
      )}
    </button>
  )
}

interface MessageBubbleProps {
  message: Message
  isOwnMessage: boolean
}

function MessageBubble({ message, isOwnMessage }: MessageBubbleProps) {
  return (
    <div className={`flex gap-3 ${isOwnMessage ? 'flex-row-reverse' : ''}`}>
      {!isOwnMessage && (
        <Avatar className="h-8 w-8 flex-shrink-0">
          <AvatarImage src={message.sender.avatar_url || undefined} alt={message.sender.name} />
          <AvatarFallback className="text-xs">{getInitials(message.sender.name)}</AvatarFallback>
        </Avatar>
      )}
      <div className={`max-w-[70%] ${isOwnMessage ? 'items-end' : ''}`}>
        <div
          className={`rounded-lg px-3 py-2 text-sm ${
            isOwnMessage
              ? 'bg-primary text-primary-foreground'
              : 'bg-muted text-foreground'
          }`}
        >
          {message.content}
        </div>
        <p className={`text-xs text-muted-foreground mt-1 ${isOwnMessage ? 'text-right' : ''}`}>
          {formatTime(message.sent_at)}
        </p>
      </div>
    </div>
  )
}

function formatRelativeTime(dateString: string): string {
  const date = new Date(dateString)
  const now = new Date()
  const diffMs = now.getTime() - date.getTime()
  const diffMins = Math.floor(diffMs / 60000)
  const diffHours = Math.floor(diffMins / 60)
  const diffDays = Math.floor(diffHours / 24)

  if (diffMins < 1) return 'now'
  if (diffMins < 60) return `${diffMins}m`
  if (diffHours < 24) return `${diffHours}h`
  if (diffDays < 7) return `${diffDays}d`
  return date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
}

function formatTime(dateString: string): string {
  return new Date(dateString).toLocaleTimeString(undefined, {
    hour: 'numeric',
    minute: '2-digit',
  })
}

export default function InboxPage() {
  const enabled = useModuleFlag('company_social_inbox')
  const { workspaceId } = useWorkspace()
  const [company, setCompany] = useState(true)
  if (!enabled) return <PersonalInbox key={workspaceId} />
  return <>
    <Tabs value={company ? 'company' : 'mine'} onValueChange={value => setCompany(value === 'company')} className="mb-6">
      <TabsList aria-label="Inbox views"><TabsTrigger value="company">Company</TabsTrigger><TabsTrigger value="mine">Mine</TabsTrigger></TabsList>
    </Tabs>
    {company ? <CompanyInbox key={workspaceId} workspaceId={workspaceId} /> : <>
      <CompanyInbox key={workspaceId} workspaceId={workspaceId} scope="mine" />
      <LinkedInMessages key={'linkedin' + workspaceId} />
    </>}
  </>
}

// LinkedIn member messages appear only where LinkedIn has opened them to this
// app. Where it has not, the list request fails and nothing is shown: the
// note under "My inbox" already says why.
function LinkedInMessages() {
  const { data, isError } = useConversations()
  if (isError || !data) return null
  return <div className="mt-8"><PersonalInbox /></div>
}

// LinkedIn answers a connected account with an upstream error (502) when it
// has not granted this app its messaging product. Anything else means the
// account is not connected.
function linkedInClosed(error: unknown) {
  return (error as { response?: { status?: number } } | null)?.response?.status === 502
}

function PersonalInbox() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const { data: conversationsData, isLoading: conversationsLoading, isError: conversationsError, error: conversationsFailure } = useConversations()
  const [selectedConversationId, setSelectedConversationId] = useState<string | null>(null)
  const { data: conversationData, isLoading: messagesLoading } = useConversation(selectedConversationId)
  const replyMutation = useReplyToConversation()
  const [replyText, setReplyText] = useState('')
  const messagesEndRef = useRef<HTMLDivElement>(null)

  const conversations = conversationsData?.conversations || []
  const messages = conversationData?.messages || []
  const selectedConversation = conversations.find(c => c.id === selectedConversationId) ?? null

  // The server announces notifications, not LinkedIn messages, so new messages
  // arrive by polling (useInbox). A notification also refreshes the list.
  const handleRealtime = useCallback(
    (rawData: unknown) => {
      if ((rawData as { type?: string }).type === 'new_notification') {
        queryClient.invalidateQueries({ queryKey: ['conversations', workspaceId] })
      }
    },
    [workspaceId, queryClient]
  )

  useActionCable({
    channel: 'NotificationChannel',
    params: { workspace_id: workspaceId },
    onReceived: handleRealtime,
    enabled: !!workspaceId,
  })

  // Auto-scroll to bottom when new messages arrive
  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' })
  }, [messages.length])

  const handleSendReply = useCallback(() => {
    if (!replyText.trim() || !selectedConversationId) return
    replyMutation.mutate(
      { conversationId: selectedConversationId, message: replyText.trim() },
      { onSuccess: () => setReplyText('') }
    )
  }, [replyText, selectedConversationId, replyMutation])

  const handleKeyDown = useCallback(
    (e: React.KeyboardEvent) => {
      if (e.key === 'Enter' && !e.shiftKey) {
        e.preventDefault()
        handleSendReply()
      }
    },
    [handleSendReply]
  )

  // Show connect state if the LinkedIn messaging endpoint returned a 404/403 (not connected)
  const linkedInNotConnected = conversationsError

  if (linkedInNotConnected && !conversationsLoading) {
    return (
      <div className="flex flex-col h-full">
        <PageHeader title="Inbox" description="Manage your LinkedIn messages" />
        {linkedInClosed(conversationsFailure) ? (
          <EmptyState
            icon={Inbox}
            title="LinkedIn messages are not available"
            description="Your LinkedIn account is connected and posting works. LinkedIn opens member messages only to approved partner apps, so read and answer them on LinkedIn."
          />
        ) : (
          <EmptyState
            icon={LinkIcon}
            title="Connect LinkedIn to access your inbox"
            description="Link your LinkedIn account to view and respond to your messages directly from Olli."
            actionLabel="Connect LinkedIn"
            onAction={() => window.location.href = '/settings?tab=integrations'}
          />
        )}
      </div>
    )
  }

  return (
    <div className="flex flex-col h-[calc(100vh-8rem)]">
      <PageHeader title="Inbox" description="Manage your LinkedIn messages" />

      <div className="flex flex-1 rounded-lg border bg-surface-raised overflow-hidden">
        {/* Conversation List - Left Panel */}
        <div className="w-80 border-r flex flex-col">
          <div className="p-3 border-b">
            <Input placeholder="Search conversations..." className="h-9" />
          </div>

          <div className="flex-1 overflow-y-auto">
            {conversationsLoading ? (
              <ConversationListSkeleton />
            ) : conversations.length === 0 ? (
              <div className="flex flex-col items-center justify-center py-12 px-4 text-center">
                <Inbox className="h-10 w-10 text-muted-foreground mb-3" />
                <p className="text-sm font-medium text-foreground">No conversations yet</p>
                <p className="text-xs text-muted-foreground mt-1">
                  Start a conversation from a prospect's profile
                </p>
              </div>
            ) : (
              <div className="space-y-0.5 p-1">
                {conversations.map((conv) => (
                  <ConversationItem
                    key={conv.id}
                    conversation={conv}
                    isActive={conv.id === selectedConversationId}
                    onClick={() => setSelectedConversationId(conv.id)}
                  />
                ))}
              </div>
            )}
          </div>
        </div>

        {/* Message Thread - Right Panel */}
        <div className="flex-1 flex flex-col">
          {!selectedConversationId ? (
            <div className="flex-1 flex items-center justify-center">
              <div className="text-center">
                <Inbox className="h-12 w-12 text-muted-foreground mx-auto mb-3" />
                <p className="text-sm font-medium text-foreground">Select a conversation</p>
                <p className="text-xs text-muted-foreground mt-1">
                  Choose a conversation from the list to view messages
                </p>
              </div>
            </div>
          ) : (
            <>
              {/* Thread Header */}
              <div className="p-4 border-b flex items-center gap-3">
                {selectedConversation && (
                  <>
                    <Avatar className="h-9 w-9">
                      <AvatarImage
                        src={selectedConversation.participants[0]?.avatar_url || undefined}
                        alt={selectedConversation.participants[0]?.name}
                      />
                      <AvatarFallback className="text-xs">
                        {getInitials(selectedConversation.participants[0]?.name || '')}
                      </AvatarFallback>
                    </Avatar>
                    <div>
                      <p className="text-sm font-medium text-foreground">
                        {selectedConversation.participants[0]?.name}
                      </p>
                      {selectedConversation.participants[0]?.linkedin_url && (
                        <a
                          href={selectedConversation.participants[0].linkedin_url}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="text-xs text-primary hover:underline"
                        >
                          View LinkedIn Profile
                        </a>
                      )}
                    </div>
                  </>
                )}
              </div>

              {/* Messages */}
              <div className="flex-1 overflow-y-auto p-4 space-y-4">
                {messagesLoading ? (
                  <MessageThreadSkeleton />
                ) : (
                  <>
                    {messages.map((msg) => (
                      <MessageBubble
                        key={msg.id}
                        message={msg}
                        isOwnMessage={msg.sender.name === 'You'}
                      />
                    ))}
                    <div ref={messagesEndRef} />
                  </>
                )}
              </div>

              {/* Reply Input */}
              <div className="p-4 border-t">
                <div className="flex items-center gap-2">
                  <Input
                    value={replyText}
                    onChange={(e) => setReplyText(e.target.value)}
                    onKeyDown={handleKeyDown}
                    placeholder="Type your reply..."
                    className="flex-1"
                    disabled={replyMutation.isPending}
                  />
                  <Button
                    size="icon"
                    onClick={handleSendReply}
                    disabled={!replyText.trim() || replyMutation.isPending}
                  >
                    <Send className="h-4 w-4" />
                  </Button>
                </div>
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  )
}
