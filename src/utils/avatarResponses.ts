// Pure readers for the avatar endpoints' JSON, kept apart from React so the
// shapes can be checked with `npm test`.

export interface ConversationSummary {
  id: string
  title: string | null
  updated_at: string
}

export type ToolOutcome = 'succeeded' | 'failed' | 'unknown'

/** The list endpoint answers `{ data: [{ id, title, updated_at }] }`. */
export function readConversationList(body: unknown): ConversationSummary[] {
  const data = (body as { data?: unknown } | null)?.data
  if (!Array.isArray(data)) {
    throw new Error('Unexpected conversation list response')
  }
  return data.filter(
    (item): item is ConversationSummary =>
      !!item && typeof item === 'object' && typeof (item as { id?: unknown }).id === 'string'
  )
}

/** The chat endpoint's agent_run_ids: the writer agents runs a turn started. */
export function readAgentRunIds(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((id): id is string => typeof id === 'string' && id.length > 0) : []
}

interface ChatMessage {
  id: string
  role: 'user' | 'assistant' | 'tool'
  content: string
  created_at: string
  agent_run_id?: string
}

/**
 * The thread with a reply added once, after a progress card for each run the
 * turn started, as history shows them.
 */
export function addReply<M extends ChatMessage>(messages: M[], reply: M, runIds: string[]): M[] {
  if (messages.some((message) => message.id === reply.id)) return messages
  const shown = new Set(messages.map((message) => message.agent_run_id).filter(Boolean))
  const cards = runIds
    .filter((id) => !shown.has(id))
    .map((id) => ({ id: `agent-run-${id}`, role: 'tool', content: '', created_at: reply.created_at, agent_run_id: id }) as M)
  return [...messages, ...cards, reply]
}

/** The transcribe endpoint answers `{ data: { text, language } }`. Blank text is "". */
export function readTranscript(body: unknown): string {
  const text = (body as { data?: { text?: unknown } } | null)?.data?.text
  return typeof text === 'string' ? text.trim() : ''
}

const EXTENSIONS: Record<string, string> = {
  'audio/webm': 'webm',
  'audio/ogg': 'ogg',
  'audio/mp4': 'mp4',
  'audio/x-m4a': 'm4a',
  'audio/aac': 'aac',
  'audio/mpeg': 'mp3',
  'audio/wav': 'wav',
}

/** The bare MIME type of a recording, without codec parameters. */
export function recordingType(mimeType: string | undefined | null): string {
  return ((mimeType || 'audio/webm').split(';')[0] ?? '').trim().toLowerCase()
}

/** A file name whose extension matches what the recorder actually produced. */
export function recordingFilename(mimeType: string | undefined | null): string {
  return `recording.${EXTENSIONS[recordingType(mimeType)] ?? 'webm'}`
}

interface SpeakableMessage {
  id: string
  role: string
  content: string
}

/**
 * The newest assistant reply not yet spoken, or null. Keyed by message ID so a
 * rerender never asks for the same reply twice.
 */
export function nextReplyToSpeak<T extends SpeakableMessage>(
  messages: T[],
  lastSpokenId: string | null
): T | null {
  const last = messages[messages.length - 1]
  if (!last || last.role !== 'assistant' || !last.content.trim()) return null
  return last.id === lastSpokenId ? null : last
}

/** A tool card's state. Missing information is "unknown", never success. */
export function toolOutcome(message: { outcome?: unknown; tool_result?: unknown }): ToolOutcome {
  if (message.outcome === 'succeeded' || message.outcome === 'failed') return message.outcome
  const success = (message.tool_result as { success?: unknown } | null | undefined)?.success
  if (success === true) return 'succeeded'
  if (success === false) return 'failed'
  return 'unknown'
}
