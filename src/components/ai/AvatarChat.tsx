import { useState, useRef, useEffect, useCallback } from 'react'
import ReactMarkdown from 'react-markdown'
import { useAvatarChat } from '@/hooks/useAvatarChat'
import { useVoiceRecording, useVoiceTranscription, useVoiceSynthesis } from '@/hooks/useVoice'
import { AvatarVoice } from './AvatarVoice'
import { Avatar, AvatarFallback } from '@/components/ui/avatar'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import {
  Send, RefreshCw, ChevronDown, ChevronUp, AlertCircle,
  MessageSquarePlus, Bot, User as UserIcon, Loader2, Sparkles,
} from 'lucide-react'
import { cn } from '@/lib/utils'
import { nextReplyToSpeak, toolOutcome } from '@/utils/avatarResponses'
import { AgentRunProgress } from '@/components/agents/AgentRunProgress'
import type { AvatarMessage } from '@/types'

const OUTCOME_STYLES = {
  succeeded: { label: 'Action completed', box: 'border-status-positive-border bg-status-positive-subtle', text: 'text-status-positive-text' },
  failed: { label: 'Action failed', box: 'border-status-negative-border bg-status-negative-subtle', text: 'text-status-negative-text' },
  unknown: { label: 'Action outcome not recorded', box: 'border-border-subtle bg-surface-canvas', text: 'text-text-primary' },
} as const

interface ToolResultCardProps {
  message: AvatarMessage
}

function ToolResultCard({ message }: ToolResultCardProps) {
  const [isExpanded, setIsExpanded] = useState(false)
  const style = OUTCOME_STYLES[toolOutcome(message)]

  return (
    <div className={cn('rounded-lg border px-3 py-2 text-xs', style.box)}>
      <button
        onClick={() => setIsExpanded(!isExpanded)}
        className="flex items-center gap-2 w-full text-left"
      >
        <span className={cn('font-medium', style.text)}>{style.label}</span>
        {message.tool_name && (
          <span className="text-muted-foreground">- {message.tool_name}</span>
        )}
        {isExpanded ? (
          <ChevronUp className="h-3 w-3 ml-auto text-muted-foreground" />
        ) : (
          <ChevronDown className="h-3 w-3 ml-auto text-muted-foreground" />
        )}
      </button>
      {isExpanded && (
        <div className="mt-2 pt-2 border-t text-xs text-muted-foreground">
          {message.content ? <p>{message.content}</p> : <p>No details were recorded for this action.</p>}
        </div>
      )}
    </div>
  )
}

function TypingIndicator() {
  return (
    <div className="flex items-center gap-3">
      <Avatar className="h-8 w-8 flex-shrink-0">
        <AvatarFallback className="bg-primary/10 text-primary text-xs">
          <Bot className="h-4 w-4" />
        </AvatarFallback>
      </Avatar>
      <div className="bg-muted rounded-lg px-4 py-3">
        <div className="flex items-center gap-1">
          <span className="w-2 h-2 bg-muted-foreground/60 rounded-full animate-bounce" style={{ animationDelay: '0ms' }} />
          <span className="w-2 h-2 bg-muted-foreground/60 rounded-full animate-bounce" style={{ animationDelay: '150ms' }} />
          <span className="w-2 h-2 bg-muted-foreground/60 rounded-full animate-bounce" style={{ animationDelay: '300ms' }} />
        </div>
      </div>
    </div>
  )
}

interface MessageItemProps {
  message: AvatarMessage
}

/** A run the avatar handed to the writer agents, followed until its drafts are saved. */
function AgentRunCard({ runId }: { runId: string }) {
  return (
    <section aria-label="Writer agents" className="rounded-lg border bg-surface-canvas px-3 py-3">
      <h3 className="mb-2 flex items-center gap-2 text-xs font-medium text-text-primary">
        <Sparkles className="h-3.5 w-3.5 text-primary" aria-hidden="true" />
        Writer agents
      </h3>
      <AgentRunProgress runId={runId} detailHint="Answer Olli here and it will ask the agents again." />
    </section>
  )
}

function MessageItem({ message }: MessageItemProps) {
  if (message.agent_run_id) {
    return (
      <div className="ml-11">
        <AgentRunCard runId={message.agent_run_id} />
      </div>
    )
  }

  if (message.role === 'tool') {
    return (
      <div className="ml-11">
        <ToolResultCard message={message} />
      </div>
    )
  }

  const isUser = message.role === 'user'

  return (
    <div className={cn('flex gap-3', isUser ? 'flex-row-reverse' : '')}>
      <Avatar className="h-8 w-8 flex-shrink-0">
        <AvatarFallback
          className={cn(
            'text-xs',
            isUser ? 'bg-surface-skeleton text-text-primary' : 'bg-primary/10 text-primary'
          )}
        >
          {isUser ? <UserIcon className="h-4 w-4" /> : <Bot className="h-4 w-4" />}
        </AvatarFallback>
      </Avatar>
      <div className={cn('max-w-[80%]', isUser ? 'items-end' : '')}>
        <div
          className={cn(
            'rounded-lg px-3 py-2 text-sm',
            isUser ? 'bg-primary text-primary-foreground' : 'bg-muted text-foreground'
          )}
        >
          {isUser ? (
            <div className="whitespace-pre-wrap">{message.content}</div>
          ) : (
            <div className="prose prose-sm prose-gray max-w-none [&>*:first-child]:mt-0 [&>*:last-child]:mb-0 [&_ul]:my-1 [&_ol]:my-1 [&_li]:my-0 [&_p]:my-1 [&_pre]:whitespace-pre-wrap [&_pre]:break-words">
              <ReactMarkdown>{message.content}</ReactMarkdown>
            </div>
          )}
        </div>
        <p
          className={cn(
            'text-xs text-muted-foreground mt-1',
            isUser ? 'text-right' : ''
          )}
        >
          {new Date(message.created_at).toLocaleTimeString(undefined, {
            hour: 'numeric',
            minute: '2-digit',
          })}
        </p>
      </div>
    </div>
  )
}

interface AvatarChatProps {
  className?: string
  chatState?: ReturnType<typeof useAvatarChat>
  /** False while the panel is closed: recording and playback stop. */
  active?: boolean
}

export function AvatarChat({ className, chatState, active = true }: AvatarChatProps) {
  const internalChat = useAvatarChat()
  const {
    messages,
    conversationId,
    sendMessage,
    retry,
    isLoading,
    isLoadingConversation,
    error,
    liveReplyId,
    startNewConversation,
  } = chatState ?? internalChat

  const [inputText, setInputText] = useState('')
  const [voiceEnabled, setVoiceEnabled] = useState(false)
  const [voiceIssue, setVoiceIssue] = useState<{ kind: 'failed' | 'empty'; message: string } | null>(null)
  const messagesEndRef = useRef<HTMLDivElement>(null)
  const inputRef = useRef<HTMLInputElement>(null)
  // The recording waiting to become a message; cleared when it is sent or discarded.
  const pendingBlobRef = useRef<Blob | null>(null)
  const lastSpokenRef = useRef<string | null>(null)

  // Voice hooks
  const recording = useVoiceRecording()
  const { audioBlob, isRecording, cancelRecording, discardRecording } = recording
  const { transcribe, isLoading: isTranscribing } = useVoiceTranscription()
  const { synthesize, audioUrl, isLoading: isSynthesizing, clearAudio } = useVoiceSynthesis()

  // Auto-scroll to bottom
  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' })
  }, [messages.length, isLoading])

  const discardVoice = useCallback(() => {
    pendingBlobRef.current = null
    discardRecording()
    setVoiceIssue(null)
  }, [discardRecording])

  // A recording becomes an ordinary text turn once it has been transcribed.
  // It is kept until then, so a failure can be retried or discarded.
  const submitRecording = useCallback(
    async (blob: Blob) => {
      pendingBlobRef.current = blob
      setVoiceIssue(null)
      try {
        const { text } = await transcribe(blob)
        if (pendingBlobRef.current !== blob) return // discarded meanwhile
        if (!text) {
          setVoiceIssue({ kind: 'empty', message: "I didn't catch anything in that recording." })
          return
        }
        pendingBlobRef.current = null
        discardRecording()
        sendMessage(text)
      } catch {
        if (pendingBlobRef.current !== blob) return
        setVoiceIssue({ kind: 'failed', message: "Couldn't turn that recording into text." })
      }
    },
    [transcribe, discardRecording, sendMessage]
  )

  // Transcribe a recording once, right after a deliberate Stop.
  useEffect(() => {
    if (audioBlob && !isRecording && pendingBlobRef.current !== audioBlob) {
      void submitRecording(audioBlob)
    }
  }, [audioBlob, isRecording, submitRecording])

  // Closing the panel stops the microphone and playback and keeps nothing.
  useEffect(() => {
    if (!active) {
      cancelRecording()
      pendingBlobRef.current = null
      setVoiceIssue(null)
      clearAudio()
    }
  }, [active, cancelRecording, clearAudio])

  // Speak each new reply once, by message ID; old and reloaded replies are not read.
  useEffect(() => {
    if (!voiceEnabled || !active || !liveReplyId) return
    const reply = nextReplyToSpeak(messages, lastSpokenRef.current)
    if (!reply || reply.id !== liveReplyId) return
    lastSpokenRef.current = reply.id
    synthesize(reply.content)
  }, [messages, liveReplyId, voiceEnabled, active, synthesize])

  const handleToggleVoice = useCallback(() => {
    if (voiceEnabled) {
      clearAudio()
    } else {
      // Only replies that arrive after turning voice on are read aloud.
      lastSpokenRef.current = liveReplyId
    }
    setVoiceEnabled(!voiceEnabled)
  }, [voiceEnabled, liveReplyId, clearAudio])

  const handleSend = useCallback(() => {
    if (!inputText.trim() || isLoading) return
    sendMessage(inputText.trim())
    setInputText('')
    inputRef.current?.focus()
  }, [inputText, isLoading, sendMessage])

  const handleKeyDown = useCallback(
    (e: React.KeyboardEvent) => {
      if (e.key === 'Enter' && !e.shiftKey) {
        e.preventDefault()
        handleSend()
      }
    },
    [handleSend]
  )

  const handleNew = useCallback(() => {
    cancelRecording()
    discardVoice()
    startNewConversation()
  }, [cancelRecording, discardVoice, startNewConversation])

  const voiceProblem = voiceIssue?.message ?? recording.error

  return (
    <div className={cn('flex flex-col h-full', className)}>
      {/* Header */}
      <div className="flex items-center justify-between px-4 py-3 border-b">
        <div className="flex items-center gap-2">
          <div className="flex h-8 w-8 items-center justify-center rounded-full bg-primary/10">
            <Bot className="h-4 w-4 text-primary" />
          </div>
          <div>
            <h3 className="text-sm font-semibold text-foreground">Ask Olli</h3>
            {conversationId && (
              <p className="text-xs text-muted-foreground">Active conversation</p>
            )}
          </div>
        </div>
        <Button
          variant="ghost"
          size="sm"
          onClick={handleNew}
          className="h-8 text-xs"
        >
          <MessageSquarePlus className="h-3.5 w-3.5 mr-1" />
          New
        </Button>
      </div>

      {/* Messages */}
      <div className="flex-1 overflow-y-auto p-4 space-y-4">
        {isLoadingConversation && (
          <div className="flex items-center justify-center h-full py-12 text-sm text-muted-foreground">
            <Loader2 className="h-4 w-4 mr-2 animate-spin" />
            Loading conversation...
          </div>
        )}

        {messages.length === 0 && !isLoadingConversation && (
          <div className="flex flex-col items-center justify-center h-full text-center py-12">
            <div className="flex h-14 w-14 items-center justify-center rounded-full bg-primary/10 mb-4">
              <Bot className="h-7 w-7 text-primary" />
            </div>
            <h3 className="text-base font-semibold text-foreground">Hi, I'm Olli!</h3>
            <p className="text-sm text-muted-foreground mt-1 max-w-xs">
              Your AI assistant. Ask me about campaigns, content strategy, analytics, or anything else.
            </p>
            <div className="flex flex-wrap gap-2 mt-4 justify-center">
              {[
                'Create a new campaign',
                'Analyze my recent posts',
                'Suggest content ideas',
                'Show my analytics',
              ].map((suggestion) => (
                <button
                  key={suggestion}
                  onClick={() => sendMessage(suggestion)}
                  disabled={isLoading}
                  className="text-xs px-3 py-1.5 rounded-full border hover:bg-muted transition-colors"
                >
                  {suggestion}
                </button>
              ))}
            </div>
          </div>
        )}

        {messages.map((msg) => (
          <MessageItem key={msg.id} message={msg} />
        ))}

        {isLoading && <TypingIndicator />}

        {error && (
          <div className="flex items-center gap-2 rounded-lg border border-status-negative-border bg-status-negative-subtle p-3">
            <AlertCircle className="h-4 w-4 text-status-negative-text flex-shrink-0" />
            <p className="text-xs text-status-negative-text flex-1">
              Something went wrong. Please try again.
            </p>
            <Button variant="ghost" size="sm" onClick={retry} disabled={isLoading} className="h-7 text-xs">
              <RefreshCw className="h-3 w-3 mr-1" />
              Retry
            </Button>
          </div>
        )}

        <div ref={messagesEndRef} />
      </div>

      {/* Voice problems: denied microphone, failed or empty transcription */}
      {voiceProblem && (
        <div className="flex items-center gap-2 px-4 py-2 border-t bg-status-warning-subtle">
          <AlertCircle className="h-4 w-4 text-status-warning-text flex-shrink-0" />
          <p className="text-xs text-status-warning-text flex-1">{voiceProblem}</p>
          {voiceIssue?.kind === 'failed' && audioBlob && (
            <Button
              variant="ghost"
              size="sm"
              className="h-7 text-xs"
              disabled={isTranscribing}
              onClick={() => void submitRecording(audioBlob)}
            >
              <RefreshCw className="h-3 w-3 mr-1" />
              Retry
            </Button>
          )}
          <Button
            variant="ghost"
            size="sm"
            className="h-7 text-xs"
            onClick={() => {
              if (voiceIssue) discardVoice()
              else recording.clearError()
              inputRef.current?.focus()
            }}
          >
            {voiceIssue ? 'Discard and type' : 'Dismiss'}
          </Button>
        </div>
      )}

      {/* Voice Controls */}
      <AvatarVoice
        isRecording={isRecording}
        isStarting={recording.isStarting}
        onStartRecording={recording.startRecording}
        onStopRecording={recording.stopRecording}
        onCancelRecording={cancelRecording}
        audioUrl={active ? audioUrl : null}
        isSynthesizing={isSynthesizing}
        isTranscribing={isTranscribing}
        recordDisabled={isLoading || !!audioBlob}
        voiceEnabled={voiceEnabled}
        onToggleVoice={handleToggleVoice}
      />

      {/* Input Area */}
      <div className="px-4 py-3 border-t">
        <div className="flex items-center gap-2">
          <Input
            ref={inputRef}
            value={inputText}
            onChange={(e) => setInputText(e.target.value)}
            onKeyDown={handleKeyDown}
            placeholder="Ask Olli anything..."
            disabled={isLoading || isRecording || isTranscribing || isLoadingConversation}
            className="flex-1"
          />
          <Button
            size="icon"
            onClick={handleSend}
            disabled={!inputText.trim() || isLoading || isLoadingConversation}
          >
            <Send className="h-4 w-4" />
          </Button>
        </div>
      </div>
    </div>
  )
}
