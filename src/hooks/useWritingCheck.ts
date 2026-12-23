import { useEffect, useMemo, useState } from 'react'
import { useDebounce } from '@/hooks/useDebounce'
import { checkWriting } from '@/lib/writingCheck/client'
import { carryIssues, type Issue, type Range } from '@/lib/writingCheck/rules'
import { useWritingCheckStore } from '@/stores/writingCheckStore'

export type WritingCheckStatus = 'off' | 'loading' | 'ready' | 'not-english' | 'failed'

const NONE: Issue[] = []
const ignoreKey = (issue: Issue) => `${issue.rule}:${issue.problem.toLowerCase()}`

/** Spelling, grammar and style issues in a text box. `tags` are never reported. */
export function useWritingCheck(text: string, tags: Range[], enabled: boolean) {
  const on = useWritingCheckStore((s) => s.on) && enabled
  const dictionary = useWritingCheckStore((s) => s.dictionary)
  const [found, setFound] = useState<{ text: string; english: boolean; issues: Issue[] } | null>(null)
  const [failed, setFailed] = useState(false)
  const [attempt, setAttempt] = useState(0)
  const [ignored, setIgnored] = useState<string[]>([])
  const settled = useDebounce(text, 400)
  const active = on && settled.trim().length > 0

  useEffect(() => {
    if (!active) return
    let current = true
    checkWriting(settled, dictionary).then(
      (result) => { if (current) { setFound({ text: settled, ...result }); setFailed(false) } },
      () => { if (current) setFailed(true) },
    )
    return () => { current = false }
  }, [active, settled, dictionary, attempt])

  const issues = useMemo(() => {
    if (!active || failed || !found) return NONE
    return carryIssues(found.issues, found.text, text).filter((issue) =>
      !ignored.includes(ignoreKey(issue)) && !tags.some((tag) => tag.start < issue.end && issue.start < tag.end))
  }, [active, failed, found, text, ignored, tags])

  const status: WritingCheckStatus = !active || !text.trim() ? 'off' : failed ? 'failed' : !found ? 'loading' : found.english ? 'ready' : 'not-english'
  return {
    status,
    issues,
    ignore: (issue: Issue) => setIgnored((all) => [...all, ignoreKey(issue)]),
    retry: () => { setFailed(false); setAttempt((n) => n + 1) },
  }
}
