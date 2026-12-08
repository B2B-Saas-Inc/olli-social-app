import { useState, useCallback, useRef, useEffect } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { avatarApi } from '@/api/avatar'
import { useWorkspace } from './useWorkspace'
import toast from 'react-hot-toast'
import type { AvatarMessage } from '@/types'

/** One user turn, tied to the thread that was open when it was sent. */
interface Turn {
  thread: number
  text: string
  turnId: string
  conversationId: string | null
}

function newTurnId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID()
  }
  return `turn-${Date.now()}-${Math.random().toString(36).slice(2, 12)}`
}

/**
 * Primary hook for avatar chat (synchronous REST endpoint).
 *
 * Every send is bound to the thread that was open at the time: switching to
 * New, another conversation or another workspace starts a new thread, and a
 * reply that arrives for an old one only refreshes History. A failed turn is
 * retried with the same client turn ID, so the server reuses the saved prompt
 * (and conversation) instead of saving it twice.
 */
export function useAvatarChat() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [messages, setMessages] = useState<AvatarMessage[]>([])
  const [conversationId, setConversationId] = useState<string | null>(null)
  const [pendingTurn, setPendingTurn] = useState<Turn | null>(null)
  const [failedTurn, setFailedTurn] = useState<Turn | null>(null)
  const [isLoadingConversation, setIsLoadingConversation] = useState(false)
  const [liveReplyId, setLiveReplyId] = useState<string | null>(null)
  const threadRef = useRef(0)
  const conversationIdRef = useRef<string | null>(null)

  const resetThread = useCallback((nextConversationId: string | null, nextMessages: AvatarMessage[]) => {
    threadRef.current += 1
    conversationIdRef.current = nextConversationId
    setConversationId(nextConversationId)
    setMessages(nextMessages)
    setPendingTurn(null)
    setFailedTurn(null)
    setIsLoadingConversation(false)
    setLiveReplyId(null)
  }, [])

  // A conversation belongs to one workspace; never carry it into another.
  useEffect(() => {
    resetThread(null, [])
  }, [workspaceId, resetThread])

  const runTurn = useCallback(
    async (turn: Turn) => {
      setPendingTurn(turn)
      setFailedTurn(null)
      try {
        const response = await avatarApi.chat(workspaceId, {
          message: turn.text,
          conversation_id: turn.conversationId ?? undefined,
          client_turn_id: turn.turnId,
        })
        queryClient.invalidateQueries({ queryKey: ['avatar-conversations', workspaceId] })
        if (turn.thread !== threadRef.current) return

        conversationIdRef.current = response.conversation_id
        setConversationId(response.conversation_id)
        setMessages((prev) =>
          prev.some((m) => m.id === response.message_id)
            ? prev
            : [
                ...prev,
                {
                  id: response.message_id,
                  role: 'assistant',
                  content: response.content,
                  created_at: response.metadata?.timestamp || new Date().toISOString(),
                },
              ]
        )
        setLiveReplyId(response.message_id)
      } catch {
        if (turn.thread !== threadRef.current) return
        setFailedTurn(turn)
        toast.error('Failed to get a response from Olli')
      } finally {
        setPendingTurn((current) => (current?.turnId === turn.turnId ? null : current))
      }
    },
    [workspaceId, queryClient]
  )

  const sendMessage = useCallback(
    (text: string) => {
      const content = text.trim()
      if (!content || pendingTurn) return

      const turn: Turn = {
        thread: threadRef.current,
        text: content,
        turnId: newTurnId(),
        conversationId: conversationIdRef.current,
      }
      setMessages((prev) => [
        ...prev,
        { id: `user-${turn.turnId}`, role: 'user', content, created_at: new Date().toISOString() },
      ])
      void runTurn(turn)
    },
    [pendingTurn, runTurn]
  )

  /** Resends the failed turn as the same turn; no second bubble, no second prompt. */
  const retry = useCallback(() => {
    if (!failedTurn || failedTurn.thread !== threadRef.current || pendingTurn) return
    void runTurn(failedTurn)
  }, [failedTurn, pendingTurn, runTurn])

  const startNewConversation = useCallback(() => {
    resetThread(null, [])
  }, [resetThread])

  const loadConversation = useCallback(
    async (convId: string) => {
      resetThread(convId, [])
      const thread = threadRef.current
      setIsLoadingConversation(true)
      try {
        const data = await avatarApi.getConversation(workspaceId, convId)
        if (thread === threadRef.current) setMessages(data.messages)
      } catch {
        if (thread !== threadRef.current) return
        toast.error('Failed to load conversation')
        resetThread(null, [])
      } finally {
        if (thread === threadRef.current) setIsLoadingConversation(false)
      }
    },
    [workspaceId, resetThread]
  )

  /** Leaves a thread that was just deleted, so the composer never points at it. */
  const handleConversationDeleted = useCallback(
    (convId: string) => {
      if (convId === conversationIdRef.current) resetThread(null, [])
    },
    [resetThread]
  )

  return {
    messages,
    conversationId,
    sendMessage,
    retry,
    isLoading: !!pendingTurn,
    isLoadingConversation,
    error: failedTurn ? new Error('Olli did not reply') : null,
    liveReplyId,
    startNewConversation,
    loadConversation,
    handleConversationDeleted,
  }
}

export function useAvatarConversations() {
  const { workspaceId } = useWorkspace()

  return useQuery({
    queryKey: ['avatar-conversations', workspaceId],
    queryFn: () => avatarApi.listConversations(workspaceId),
    enabled: !!workspaceId,
  })
}

export function useDeleteAvatarConversation() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (conversationId: string) =>
      avatarApi.deleteConversation(workspaceId, conversationId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['avatar-conversations', workspaceId] })
      toast.success('Conversation deleted')
    },
    onError: () => {
      toast.error('Failed to delete conversation')
    },
  })
}
