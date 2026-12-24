import { forwardRef, useId, useImperativeHandle, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type ReactNode } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Building2, Link2, Loader2, User } from 'lucide-react'
import toast from 'react-hot-toast'
import { mentionsApi, type MentionPick } from '@/api/mentions'
import { useDebounce } from '@/hooks/useDebounce'
import { useUiPreferences } from '@/hooks/useUiPreferences'
import { useWritingCheck } from '@/hooks/useWritingCheck'
import { WritingSuggestions } from '@/components/compose/WritingSuggestions'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Popover, PopoverAnchor, PopoverContent } from '@/components/ui/popover'
import { Textarea, type TextareaProps } from '@/components/ui/textarea'
import {
  applyDisplayEdit, identityOn, insertMention, mentionQuery, rememberMentions, toDisplay,
  type MentionProfile, type MentionSuggestion,
} from '@/lib/mentions'
import { PLATFORM_NAMES } from '@/lib/social'
import type { Issue, IssueKind } from '@/lib/writingCheck/rules'
import { cn } from '@/lib/utils'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { useWritingCheckStore } from '@/stores/writingCheckStore'
import { apiErrorMessage } from '@/utils/apiError'
import type { SocialPlatform } from '@/types'

interface Props extends Omit<TextareaProps, 'value' | 'onChange'> {
  /** The stored text, with "@[Name](mention:<id>)" tokens. */
  value: string
  onChange: (value: string) => void
  /** The box around it draws the border and the focus ring. */
  framed?: boolean
}

const SOURCE_LABELS: Record<MentionSuggestion['source'], string> = {
  mention: 'Tagged before', user: 'Workspace member', company: 'Company page',
  tracked_profile: 'Tracked profile', bluesky: 'Bluesky', linkedin: 'LinkedIn',
}
const NETWORKS: SocialPlatform[] = ['linkedin', 'twitter', 'bluesky', 'threads', 'instagram']

type Option = { kind: 'suggestion'; suggestion: MentionSuggestion } | { kind: 'linkedin' }

/**
 * A textarea where typing "@" suggests people and companies to tag. It shows
 * each tag as the name and keeps the token in the stored text. Clichés are
 * underlined by the font itself (src/fonts/slop-sans), never in the text.
 * Spelling and grammar issues are underlined behind it and listed under it.
 */
export const MentionTextarea = forwardRef<HTMLTextAreaElement, Props>(function MentionTextarea(
  { value, onChange, className, readOnly, onKeyDown, framed = false, ...props }, forwarded,
) {
  const workspaceId = useWorkspaceStore((s) => s.currentWorkspace?.id)
  const { underlineCliches } = useUiPreferences()
  const underline = underlineCliches && !readOnly
  const textarea = useRef<HTMLTextAreaElement>(null)
  const backdrop = useRef<HTMLDivElement>(null)
  useImperativeHandle(forwarded, () => textarea.current as HTMLTextAreaElement)
  const listId = useId()

  const display = useMemo(() => toDisplay(value), [value])
  const writing = useWritingCheck(display.text, display.mentions, !readOnly)
  const addWord = useWritingCheckStore((s) => s.addWord)
  const [caretAt, setCaretAt] = useState(-1)
  const selected = writing.issues.find((issue) => caretAt >= issue.start && caretAt <= issue.end)
  const [typing, setTyping] = useState<{ from: number; to: number; query: string } | null>(null)
  const [anchor, setAnchor] = useState({ top: 0, left: 0 })
  const [active, setActive] = useState(0)
  const [linkedin, setLinkedin] = useState<{ from: number; to: number } | null>(null)
  const [saving, setSaving] = useState(false)
  const pendingCaret = useRef<number | null>(null)

  useLayoutEffect(() => {
    if (pendingCaret.current === null || !textarea.current) return
    textarea.current.setSelectionRange(pendingCaret.current, pendingCaret.current)
    pendingCaret.current = null
  })

  const query = useDebounce(typing?.query.trim() ?? '', 150)
  const open = !readOnly && (!!typing || !!linkedin)
  const local = useQuery({
    queryKey: ['mention-suggestions', workspaceId, query],
    queryFn: () => mentionsApi.suggestions(workspaceId as string, query),
    enabled: !!workspaceId && !!typing,
    staleTime: 30_000,
  })
  const bluesky = useQuery({
    queryKey: ['mention-bluesky', workspaceId, query],
    queryFn: () => mentionsApi.bluesky(workspaceId as string, query),
    enabled: !!workspaceId && !!typing && query.length >= 2,
    staleTime: 5 * 60_000,
  })
  const options: Option[] = useMemo(() => {
    const seen = new Set<string>()
    const found = [...(local.data ?? []), ...(bluesky.data ?? [])].filter((s) => !seen.has(s.key) && !!seen.add(s.key))
    return [...found.map((suggestion) => ({ kind: 'suggestion' as const, suggestion })), { kind: 'linkedin' as const }]
  }, [local.data, bluesky.data])
  const current = Math.min(active, options.length - 1)

  function track(markup: string, caret: number) {
    const found = mentionQuery(toDisplay(markup), caret)
    if (!found) return setTyping(null)
    if (found.from !== typing?.from) setActive(0)
    setTyping({ from: found.from, to: caret, query: found.query })
    if (textarea.current) setAnchor(caretPoint(textarea.current, found.from))
  }

  function change(next: string, caret: number) {
    const markup = applyDisplayEdit(value, next, caret)
    const shown = toDisplay(markup).text
    // A deletion that took a whole tag leaves the caret where the tag was.
    if (shown !== next) pendingCaret.current = Math.max(0, caret - (next.length - shown.length))
    onChange(markup)
    setLinkedin(null)
    track(markup, pendingCaret.current ?? caret)
  }

  function select(issue: Issue) {
    textarea.current?.focus()
    textarea.current?.setSelectionRange(issue.start, issue.end)
    setCaretAt(issue.start)
  }

  function fix(issue: Issue, replacement: string) {
    let { start } = issue
    // Taking out a word takes out the space before it as well.
    if (!replacement && display.text[start - 1] === ' ' && !/\w/.test(display.text[issue.end] ?? '')) start -= 1
    textarea.current?.focus()
    textarea.current?.setSelectionRange(start, issue.end)
    // Typed in, so that Undo brings the old text back. Deprecated, with no replacement.
    const typed = replacement ? document.execCommand('insertText', false, replacement) : document.execCommand('delete')
    if (!typed) change(display.text.slice(0, start) + replacement + display.text.slice(issue.end), start + replacement.length)
  }

  function insert(profile: MentionProfile, range: { from: number; to: number }) {
    rememberMentions([profile])
    const { markup, caret } = insertMention(value, range.from, range.to, profile)
    pendingCaret.current = caret
    onChange(markup)
    setTyping(null)
    setLinkedin(null)
    textarea.current?.focus()
  }

  async function pick(option: Option) {
    if (!typing || !workspaceId) return
    if (option.kind === 'linkedin') return setLinkedin({ from: typing.from, to: typing.to })
    const { suggestion } = option
    await save({ key: suggestion.source === 'mention' && suggestion.id ? `mention:${suggestion.id}` : suggestion.key }, typing)
  }

  async function save(choice: MentionPick, range: { from: number; to: number }) {
    if (!workspaceId) return
    setSaving(true)
    try {
      insert(await mentionsApi.pick(workspaceId, choice), range)
    } catch (error) {
      toast.error(apiErrorMessage(error, 'That person could not be tagged.'))
    } finally {
      setSaving(false)
    }
  }

  function keyDown(event: KeyboardEvent<HTMLTextAreaElement>) {
    if (typing && !linkedin) {
      if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
        event.preventDefault()
        const step = event.key === 'ArrowDown' ? 1 : -1
        setActive((current + step + options.length) % options.length)
        return
      }
      if ((event.key === 'Enter' || event.key === 'Tab') && !event.shiftKey && !saving) {
        event.preventDefault()
        const option = options[current]
        if (option) void pick(option)
        return
      }
      if (event.key === 'Escape') {
        event.preventDefault()
        event.stopPropagation()
        setTyping(null)
        return
      }
    }
    onKeyDown?.(event)
  }

  const optionId = (index: number) => `${listId}-option-${index}`

  return (
    <div className="w-full min-w-0">
    <div className="relative rounded-md bg-surface-raised">
      <div
        ref={backdrop}
        aria-hidden="true"
        className={cn(
          'pointer-events-none absolute inset-0 overflow-hidden whitespace-pre-wrap break-words rounded-md border border-transparent px-3 py-2 text-sm text-transparent',
          underline && 'underline-cliches-backdrop',
        )}
      >
        {highlight(display, writing.issues)}
      </div>
      <Textarea
        // The browser's own check would underline the same words twice.
        spellCheck={writing.status !== 'ready'}
        {...props}
        ref={textarea}
        data-framed={framed ? '' : undefined}
        readOnly={readOnly}
        value={display.text}
        className={cn('relative bg-transparent', underline && 'underline-cliches', framed && 'resize-y border-transparent focus-visible:ring-0 focus-visible:ring-offset-0', className)}
        role="combobox"
        aria-autocomplete="list"
        aria-expanded={open && !!typing}
        aria-controls={open ? listId : undefined}
        aria-activedescendant={typing && !linkedin ? optionId(current) : undefined}
        onChange={(event) => change(event.target.value, event.target.selectionEnd)}
        onSelect={(event) => {
          const target = event.currentTarget
          setCaretAt(target.selectionStart)
          // Typing is tracked in onChange; this follows the caret as it moves.
          if (target.value === display.text && target.selectionStart === target.selectionEnd && !linkedin) track(value, target.selectionEnd)
        }}
        onScroll={(event) => {
          if (backdrop.current) backdrop.current.scrollTop = event.currentTarget.scrollTop
        }}
        onBlur={() => setTimeout(() => {
          if (!document.activeElement?.closest('[data-mention-picker]')) setTyping(null)
        }, 0)}
        onKeyDown={keyDown}
      />
      <Popover open={open} onOpenChange={(next) => { if (!next) { setTyping(null); setLinkedin(null) } }}>
        <PopoverAnchor asChild>
          <span className="pointer-events-none absolute h-5 w-0" style={{ top: anchor.top, left: anchor.left }} />
        </PopoverAnchor>
        <PopoverContent
          data-mention-picker=""
          align="start"
          className="w-80 p-1"
          onOpenAutoFocus={(event) => event.preventDefault()}
          onCloseAutoFocus={(event) => event.preventDefault()}
          onInteractOutside={(event) => { if (event.target === textarea.current) event.preventDefault() }}
        >
          {linkedin ? (
            <LinkedinForm saving={saving} onCancel={() => { setLinkedin(null); textarea.current?.focus() }}
              onSubmit={(profile, name) => save({ key: 'linkedin', profile, name }, linkedin)} />
          ) : (
            <ul id={listId} role="listbox" aria-label="People and companies to tag" className="max-h-72 overflow-y-auto">
              {options.map((option, index) => (
                <li
                  key={option.kind === 'linkedin' ? 'linkedin' : option.suggestion.key}
                  id={optionId(index)}
                  role="option"
                  aria-selected={index === current}
                  className={cn('flex cursor-pointer items-center gap-2 rounded px-2 py-1.5 text-sm', index === current && 'bg-accent')}
                  onMouseEnter={() => setActive(index)}
                  onMouseDown={(event) => { event.preventDefault(); void pick(option) }}
                >
                  {option.kind === 'linkedin'
                    ? <><Link2 className="h-4 w-4 shrink-0 text-muted-foreground" aria-hidden="true" /><span>Tag someone on LinkedIn by link or URN</span></>
                    : <SuggestionRow suggestion={option.suggestion} />}
                </li>
              ))}
              {(local.isFetching || bluesky.isFetching || saving) && (
                <li className="flex items-center gap-2 px-2 py-1.5 text-xs text-muted-foreground" aria-live="polite">
                  <Loader2 className="h-3.5 w-3.5 animate-spin" aria-hidden="true" /> {saving ? 'Tagging...' : 'Searching...'}
                </li>
              )}
            </ul>
          )}
        </PopoverContent>
      </Popover>
    </div>
    <div className={cn(framed && 'px-3')}>
      <WritingSuggestions status={writing.status} issues={writing.issues} selected={selected} onSelect={select} onFix={fix}
        onIgnore={writing.ignore} onAddWord={addWord} onRetry={writing.retry} />
    </div>
    </div>
  )
})

function SuggestionRow({ suggestion }: { suggestion: MentionSuggestion }) {
  const profile = { ...suggestion, id: suggestion.id ?? '' }
  const networks = NETWORKS.filter((platform) => identityOn(profile, platform))
  const Icon = suggestion.kind === 'organization' ? Building2 : User
  const handle = suggestion.identities.twitter_handle ?? suggestion.identities.bluesky_handle ??
    suggestion.identities.instagram_username ?? suggestion.identities.threads_username
  return (
    <>
      {suggestion.avatar_url
        ? <img src={suggestion.avatar_url} alt="" className="h-7 w-7 shrink-0 rounded-full object-cover" />
        : <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-muted"><Icon className="h-4 w-4 text-muted-foreground" aria-hidden="true" /></span>}
      <span className="min-w-0 flex-1">
        <span className="block truncate font-medium">{suggestion.name}</span>
        <span className="block truncate text-xs text-muted-foreground">
          {[handle && `@${handle}`, SOURCE_LABELS[suggestion.source]].filter(Boolean).join(' · ')}
        </span>
      </span>
      <span className="shrink-0 text-[11px] text-muted-foreground">
        {networks.length > 0 ? networks.map((p) => PLATFORM_NAMES[p]).join(', ') : 'Name only'}
      </span>
    </>
  )
}

function LinkedinForm({ saving, onSubmit, onCancel }: { saving: boolean; onSubmit: (profile: string, name: string) => void; onCancel: () => void }) {
  const [profile, setProfile] = useState('')
  const [name, setName] = useState('')
  const company = /\/(company|showcase|school)\/|urn:li:(organization|company):/i.test(profile)
  return (
    <form
      className="space-y-2 p-2"
      onSubmit={(event) => { event.preventDefault(); onSubmit(profile, name) }}
      onKeyDown={(event) => { if (event.key === 'Escape') { event.preventDefault(); onCancel() } }}
    >
      <label className="block space-y-1 text-xs font-medium">
        LinkedIn profile or company link, or URN
        <Input autoFocus value={profile} onChange={(e) => setProfile(e.target.value)} placeholder="linkedin.com/in/jane-smith, a company link or a URN" />
      </label>
      <label className="block space-y-1 text-xs font-medium">
        Name as it appears on LinkedIn {company && <span className="font-normal text-muted-foreground">(optional for a company page)</span>}
        <Input value={name} onChange={(e) => setName(e.target.value)} placeholder={company ? 'Acme Inc.' : 'Jane Smith'} />
      </label>
      <p className="text-xs text-muted-foreground">
        LinkedIn tags a person when this is their first, last or full name, and a company only by its full name. Any other name shows as plain text.
        A person's profile link or handle works when they follow one of your LinkedIn pages; otherwise paste their URN.
      </p>
      <div className="flex justify-end gap-2">
        <Button type="button" variant="ghost" size="sm" onClick={onCancel}>Cancel</Button>
        <Button type="submit" size="sm" disabled={saving || !profile.trim() || (!company && !name.trim())}>
          {saving && <Loader2 className="mr-1 h-3.5 w-3.5 animate-spin" aria-hidden="true" />} Tag
        </Button>
      </div>
    </form>
  )
}

const UNDERLINES: Record<IssueKind, string> = {
  spelling: 'decoration-red-600', grammar: 'decoration-blue-600', style: 'decoration-blue-600',
}

/** The text again, invisible, with its tags shaded and its writing issues underlined. The two never overlap. */
function highlight(display: ReturnType<typeof toDisplay>, issues: Issue[]): ReactNode[] {
  const parts: ReactNode[] = []
  let last = 0
  const marks = [
    ...display.mentions.map((m) => ({ start: m.start, end: m.end, className: 'rounded-sm bg-primary/15' })),
    ...issues.map((i) => ({ start: i.start, end: i.end, className: cn('bg-transparent underline decoration-dotted decoration-2 underline-offset-4', UNDERLINES[i.kind]) })),
  ].sort((a, b) => a.start - b.start)
  for (const { start, end, className } of marks) {
    parts.push(display.text.slice(last, start))
    parts.push(<mark key={start} className={cn('text-transparent', className)}>{display.text.slice(start, end)}</mark>)
    last = end
  }
  // A final newline needs something after it to take up its line.
  parts.push(display.text.slice(last) + '\u200b')
  return parts
}

const MIRRORED = [
  'boxSizing', 'width', 'borderTopWidth', 'borderRightWidth', 'borderBottomWidth', 'borderLeftWidth',
  'paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft', 'fontFamily', 'fontSize', 'fontWeight',
  'fontStyle', 'letterSpacing', 'lineHeight', 'textTransform', 'wordSpacing', 'tabSize',
] as const

/** Where a character of the textarea sits, relative to the textarea's box. */
function caretPoint(textarea: HTMLTextAreaElement, position: number): { top: number; left: number } {
  const mirror = document.createElement('div')
  const style = getComputedStyle(textarea)
  for (const property of MIRRORED) mirror.style[property] = style[property]
  Object.assign(mirror.style, { position: 'absolute', visibility: 'hidden', whiteSpace: 'pre-wrap', overflowWrap: 'break-word', top: '0', left: '-9999px' })
  mirror.textContent = textarea.value.slice(0, position)
  const marker = document.createElement('span')
  marker.textContent = textarea.value.slice(position) || '.'
  mirror.appendChild(marker)
  document.body.appendChild(mirror)
  const point = {
    top: textarea.offsetTop + marker.offsetTop - textarea.scrollTop,
    left: Math.min(textarea.offsetLeft + marker.offsetLeft, textarea.offsetLeft + textarea.clientWidth - 16),
  }
  mirror.remove()
  return point
}
