import { useDeferredValue, useMemo } from 'react'
import { useQuery } from '@tanstack/react-query'
import { isLongEnough, MAX_WORDS, MIN_WORDS, scorePassage, type AiScoreResult, type Weights } from '@/lib/aiScore/aiScore'
import weightsUrl from '@/lib/aiScore/weights.json?url'

const HELP =
  `Estimates how AI-written this reads, from English letter patterns in the first ${MAX_WORDS} words. ` +
  '50 or more reads like AI. It is a style check, not proof of who wrote it, and it can be wrong. Your text stays in your browser.'

async function loadWeights(): Promise<Weights> {
  const response = await fetch(weightsUrl)
  if (!response.ok) throw new Error(`AI score weights: ${response.status}`)
  return response.json()
}

function describe(result: AiScoreResult): string {
  if (result.status === 'short') return `AI\u00a0score: needs ${MIN_WORDS} words`
  if (result.status === 'unsupported') return 'AI\u00a0score: English posts only'
  const label = result.readsLikeAi ? 'reads like AI' : 'no strong AI signs'
  return `AI\u00a0score: ${result.score}/100, ${label}${result.firstWordsOnly ? ` (first ${MAX_WORDS} words)` : ''}`
}

/** How AI-written the post reads, as part of a line of text. The weights download once a post is long enough to score. */
export function AiScore({ text, whenLongEnough = false }: { text: string; /** Shows nothing until there are enough words to score. */ whenLongEnough?: boolean }) {
  // Scoring a keystroke can wait until the text box has painted it.
  const deferred = useDeferredValue(text)
  const { data: weights, isError } = useQuery({
    queryKey: ['ai-score-weights'],
    queryFn: loadWeights,
    enabled: isLongEnough(deferred),
    staleTime: Infinity,
  })
  const summary = useMemo(() => {
    if (isLongEnough(deferred) && !weights) return isError ? 'AI\u00a0score: unavailable' : 'AI\u00a0score: checking…'
    return describe(scorePassage(deferred, weights ?? {}))
  }, [deferred, weights, isError])

  if (whenLongEnough && !isLongEnough(deferred)) return null
  return (
    <>
      {whenLongEnough && ' · '}
      <span title={HELP}>{summary}</span>
      <span className="sr-only">. {HELP}</span>
      {' · '}
      <a href="https://ecogpt.com" target="_blank" rel="noopener noreferrer" className="underline underline-offset-2 hover:text-text-primary">
        Powered by EcoGPT
      </a>
    </>
  )
}
