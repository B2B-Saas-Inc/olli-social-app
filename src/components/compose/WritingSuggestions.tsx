import { useState } from 'react'
import { Button } from '@/components/ui/button'
import type { WritingCheckStatus } from '@/hooks/useWritingCheck'
import type { Issue, IssueKind } from '@/lib/writingCheck/rules'
import { cn } from '@/lib/utils'

interface Props {
  status: WritingCheckStatus
  issues: Issue[]
  /** The issue the caret is in. */
  selected: Issue | undefined
  onSelect: (issue: Issue) => void
  onFix: (issue: Issue, fix: string) => void
  onIgnore: (issue: Issue) => void
  onAddWord: (word: string) => void
  onRetry: () => void
}

const KINDS: Record<IssueKind, string> = { spelling: 'Spelling', grammar: 'Grammar', style: 'Style' }
const SHOWN = 4

function summary(status: WritingCheckStatus, count: number): string {
  if (status === 'loading') return 'Loading the spelling and grammar check…'
  if (status === 'not-english') return 'Spelling and grammar: English posts only'
  if (status === 'failed') return 'Spelling and grammar could not load.'
  return count === 0 ? 'No spelling or grammar issues found' : `${count} writing ${count === 1 ? 'suggestion' : 'suggestions'}`
}

export function WritingSuggestions({ status, issues, selected, onSelect, onFix, onIgnore, onAddWord, onRetry }: Props) {
  const [all, setAll] = useState(false)
  if (status === 'off') return null
  const first = issues.slice(0, SHOWN)
  const shown = all ? issues : selected && !first.includes(selected) ? [selected, ...first.slice(0, SHOWN - 1)] : first
  return (
    <section aria-label="Writing suggestions" className="mt-2 text-xs text-text-secondary">
      <p role="status">{summary(status, issues.length)}</p>
      {status === 'failed' && <Button type="button" variant="link" size="sm" className="h-auto p-0 text-xs" onClick={onRetry}>Try again</Button>}
      {shown.length > 0 && (
        <ul className="mt-1 divide-y divide-border-subtle border-y border-border-subtle">
          {shown.map((issue) => (
            <li key={`${issue.start}:${issue.rule}`} className={cn('flex flex-wrap items-center gap-x-3 gap-y-1 px-1 py-2', issue === selected && 'bg-accent')}>
              <button type="button" className="min-w-0 flex-1 basis-52 text-left" onClick={() => onSelect(issue)}>
                <span className="font-medium text-text-primary">{KINDS[issue.kind]}: “{issue.problem.trim() || 'space'}”</span>{' '}
                <span>{issue.message}</span>
              </button>
              <span className="flex flex-wrap items-center gap-1">
                {issue.fixes.map((fix) => (
                  <Button key={fix} type="button" variant="outline" size="sm" className="h-7 px-2 text-xs" onClick={() => onFix(issue, fix)}
                    aria-label={fix.trim() ? `Change “${issue.problem}” to “${fix}”` : `Remove “${issue.problem}”`}>
                    {fix.trim() || 'Remove'}
                  </Button>
                ))}
                {issue.rule === 'SpellCheck' && (
                  <Button type="button" variant="ghost" size="sm" className="h-7 px-2 text-xs" onClick={() => onAddWord(issue.problem)}
                    aria-label={`Add “${issue.problem}” to dictionary`}>
                    Add to dictionary
                  </Button>
                )}
                <Button type="button" variant="ghost" size="sm" className="h-7 px-2 text-xs" onClick={() => onIgnore(issue)} aria-label={`Ignore “${issue.problem}”`}>
                  Ignore
                </Button>
              </span>
            </li>
          ))}
        </ul>
      )}
      {issues.length > SHOWN && (
        <Button type="button" variant="link" size="sm" className="mt-1 h-auto p-0 text-xs" onClick={() => setAll(!all)}>
          {all ? 'Show fewer' : `Show all ${issues.length}`}
        </Button>
      )}
    </section>
  )
}
