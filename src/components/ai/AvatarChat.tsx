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
  MessageSquarePlus, Bot, User as UserIcon,
} from 'lucide-react'
import { cn } from '@/lib/utils'
import type { AvatarMessage } from '@/types'

interface ToolResultCardProps {
  message: AvatarMessage
}

function ToolResultCard({ message }: ToolResultCardProps) {
  const [isExpanded, setIsExpanded] = useState(false)
  const isSuccess = message.tool_result
    ? (message.tool_result as { success?: boolean }).success
    : true

  return (
    <div
      className={cn(
        'rounded-lg border px-3 py-2 text-xs',
        isSuccess ? 'border-green-200 bg-green-50' : 'border-red-200 bg-red-50'
      )}
    >
      <button
        onClick={() => setIsExpanded(!isExpanded)}
        className="flex items-center gap-2 w-full text-left"
      >
        <span className={cn('font-medium', isSuccess ? 'text-green-700' : 'text-red-700')}>
          {isSuccess ? 'Action completed' : 'Action failed'}
        </span>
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
          <p>{message.content}</p>
          {message.tool_result && (
            <pre className="mt-1 p-2 bg-white rounded text-xs overflow-x-auto">
              {JSON.stringify(message.tool_result, null, 2)}
            </pre>
          )}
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

function MessageItem({ message }: MessageItemProps) {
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
            isUser ? 'bg-gray-200 text-gray-700' : 'bg-primary/10 text-primary'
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
}

export function AvatarChat({ className, chatState }: AvatarChatProps) {
  const internalChat = useAvatarChat()
  const {
    messages,
    conversationId,
    sendMessage,
    isLoading,
    error,
    startNewConversation,
  } = chatState ?? internalChat

  const [inputText, setInputText] = useState('')
  const [voiceEnabled, setVoiceEnabled] = useState(false)
  const messagesEndRef = useRef<HTMLDivElement>(null)
  const inputRef = useRef<HTMLInputElement>(null)

  // Voice hooks
  const { audioBlob, isRecording, startRecording, stopRecording, clearRecording } = useVoiceRecording()
  const { transcribe, transcript, isLoading: isTranscribing, clearTranscript } = useVoiceTranscription()
  const { synthesize, audioUrl, isLoading: isSynthesizing } = useVoiceSynthesis()

  // Auto-scroll to bottom
  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' })
  }, [messages.length, isLoading])

  // Handle audio recording completion
  useEffect(() => {
    if (audioBlob && !isRecording) {
      transcribe(audioBlob)
      clearRecording()
    }
  }, [audioBlob, isRecording, transcribe, clearRecording])

  // Handle transcript -> send as message
  useEffect(() => {
    if (transcript) {
      sendMessage(transcript)
      clearTranscript()
    }
  }, [transcript, sendMessage, clearTranscript])

  // Auto-synthesize last assistant message when voice is enabled
  useEffect(() => {
    if (voiceEnabled && messages.length > 0) {
      const lastMsg = messages[messages.length - 1]
      if (lastMsg.role === 'assistant' && lastMsg.content) {
        synthesize(lastMsg.content)
      }
    }
  }, [messages, voiceEnabled, synthesize])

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

  const handleRetry = useCallback(() => {
    if (messages.length > 0) {
      const lastUserMsg = [...messages].reverse().find((m) => m.role === 'user')
      if (lastUserMsg) {
        sendMessage(lastUserMsg.content)
      }
    }
  }, [messages, sendMessage])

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
          onClick={startNewConversation}
          className="h-8 text-xs"
        >
          <MessageSquarePlus className="h-3.5 w-3.5 mr-1" />
          New
        </Button>
      </div>

      {/* Messages */}
      <div className="flex-1 overflow-y-auto p-4 space-y-4">
        {messages.length === 0 && (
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
          <div className="flex items-center gap-2 rounded-lg border border-red-200 bg-red-50 p-3">
            <AlertCircle className="h-4 w-4 text-red-500 flex-shrink-0" />
            <p className="text-xs text-red-700 flex-1">
              Something went wrong. Please try again.
            </p>
            <Button variant="ghost" size="sm" onClick={handleRetry} className="h-7 text-xs">
              <RefreshCw className="h-3 w-3 mr-1" />
              Retry
            </Button>
          </div>
        )}

        <div ref={messagesEndRef} />
      </div>

      {/* Voice Controls */}
      <AvatarVoice
        isRecording={isRecording}
        onStartRecording={startRecording}
        onStopRecording={stopRecording}
        audioUrl={audioUrl}
        isSynthesizing={isSynthesizing}
        isTranscribing={isTranscribing}
        voiceEnabled={voiceEnabled}
        onToggleVoice={() => setVoiceEnabled(!voiceEnabled)}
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
            disabled={isLoading || isRecording || isTranscribing}
            className="flex-1"
          />
          <Button
            size="icon"
            onClick={handleSend}
            disabled={!inputText.trim() || isLoading}
          >
            <Send className="h-4 w-4" />
          </Button>
        </div>
      </div>
    </div>
  )
}
