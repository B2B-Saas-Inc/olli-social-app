import type { AgentRun, AgentRunOutput, AgentRunStep } from '@/api/agentRuns'

/** Where one post of a run is: one per author and network in the brief. */
export type RunCardState = 'waiting' | 'writing' | 'ready' | 'question' | 'failed' | 'stopped'

export interface RunCard {
  key: string
  platform: string
  authorId: string | null
  authorName: string | null
  state: RunCardState
  /** How many times a writer tried this post. */
  attempts: number
  draftId?: string
  /** The draft's text now; null when the draft was deleted since. */
  text?: string | null
  /** The image on the draft now. */
  image?: { url: string | null; alt: string }
  question?: string
  /** Why it has no draft, in plain words. */
  reason?: string
  /** A note on progress, such as a retry. */
  note?: string
}

type CardRun = Pick<AgentRun, 'status' | 'input' | 'output' | 'error'> & {
  steps?: AgentRunStep[]
  authors?: Record<string, string>
  draft_texts?: Record<string, string>
  draft_images?: Record<string, { url: string | null; alt_text: string | null }>
}

const finished = (status: AgentRun['status']) => status !== 'queued' && status !== 'running'

// The writer's failure ("No LinkedIn draft passed its checks. Most failed
// because: ...") in the person's words. Patterns match the reasons in
// Agents::PlatformWriter::Judge and CandidateChecks.
const REASONS: Array<[RegExp, string]> = [
  [/states a fact|not in the brief/i,
    "Every draft added a fact, number or quote the brief doesn't give. Add a source for it to stand on."],
  [/links you weren't given/i, "Every draft linked to a page the brief doesn't give."],
  [/comments, likes or shares/i, 'Every draft fished for likes or comments.'],
  [/keep internal/i, 'Every draft gave away something that looked internal.'],
  [/shape of a good post/i, "None of the drafts read like a post for this network."],
  [/blocked words?/i, 'Every draft used a word your workspace blocks.'],
  [/characters?/i, 'Every draft came out too long for this network.'],
  [/hashtags?/i, 'Every draft used more hashtags than this network allows.'],
  [/markdown/i, 'Every draft used formatting this network shows as symbols.'],
]

export function plainReason(error: string | null | undefined): string {
  if (!error) return "The writer couldn't finish this post."
  const match = REASONS.find(([pattern]) => pattern.test(error))
  return match ? match[1] : error
}

/** The orchestrator's closing note without markdown, emoji markers or ids. */
export function plainSummary(summary: string | undefined): string {
  if (!summary) return ''
  return summary
    .replace(/\(?\s*draft id:?\s*`?[\w-]+`?\s*\)?/gi, '')
    .replace(/^\s*(-{3,}|\*{3,})\s*$/gm, '')
    .replace(/\s+-{3,}\s+/g, ' ')
    .replace(/\*\*|__|`/g, '')
    .replace(/(?:✅|❌|⚠|✔|✖)\uFE0F?/gu, '')
    .replace(/^\s*[-*•]\s+/gm, '')
    .replace(/([:.])\s+[-*•]\s+/g, '$1 ')
    .replace(/[ \t]+/g, ' ')
    .replace(/\s*\n\s*/g, '\n')
    .replace(/\s+([.,:;])/g, '$1')
    .trim()
}

/** One card per author and network the brief asked for, in the brief's order. */
export function agentRunCards(run: CardRun): RunCard[] {
  const platforms = (run.input?.platforms ?? []) as string[]
  const authorIds: Array<string | null> = run.input?.author_ids?.length ? run.input.author_ids : [null]
  const output = (finished(run.status) ? run.output : {}) as Partial<AgentRunOutput>
  const steps = (run.steps ?? []).filter((step) => step.agent === 'platform_writer')

  return authorIds.flatMap((authorId) =>
    platforms.map((platform) => {
      const same = (row: { platform: string | null; author_id: string | null }) =>
        row.platform === platform && (authorId === null || row.author_id === authorId)
      const tries = steps.filter(same)
      const last = tries[tries.length - 1]
      const card: RunCard = {
        key: `${authorId ?? 'me'}-${platform}`,
        platform,
        authorId,
        authorName: authorId ? run.authors?.[authorId] ?? null : null,
        state: 'waiting',
        attempts: tries.length,
      }

      const draft = (output.drafts ?? []).find(same)
      if (draft) {
        const text = run.draft_texts?.[draft.draft_id]
        const image = run.draft_images?.[draft.draft_id]
        return {
          ...card, state: 'ready', draftId: draft.draft_id, text: text === undefined ? null : text,
          ...(image && { image: { url: image.url, alt: image.alt_text ?? '' } }),
        }
      }
      const ask = (output.needs_detail ?? []).find(same)
      if (ask) return { ...card, state: 'question', question: ask.question }

      if (run.status === 'failed' || run.status === 'halted') {
        return { ...card, state: 'stopped', reason: run.error || (run.status === 'halted' ? 'Agents are stopped.' : 'The run failed.') }
      }
      if (finished(run.status)) {
        return { ...card, state: 'failed', reason: plainReason(last?.error) }
      }
      if (!last) return card
      if (last.status === 'failed') {
        return { ...card, state: 'writing', note: "The first try didn't pass its checks. Trying another angle." }
      }
      if (last.status === 'succeeded') return { ...card, state: 'writing', note: 'Saving the draft.' }
      const retry = tries.length > 1 ? "Second try, from another angle: the first didn't pass its checks." : undefined
      return { ...card, state: last.status === 'queued' ? 'waiting' : 'writing', note: retry }
    }),
  )
}

/** A few words on the whole run, from its cards. */
export function agentRunHeadline(status: AgentRun['status'], cards: RunCard[]): string {
  const count = (state: RunCardState) => cards.filter((card) => card.state === state).length
  const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`
  if (status === 'queued') return 'Waiting to start…'
  if (status === 'running') return `Writing ${plural(cards.length, 'post', 'posts')}…`
  const parts = [
    count('ready') ? `${plural(count('ready'), 'draft', 'drafts')} ready` : null,
    count('question') ? `${plural(count('question'), 'post needs', 'posts need')} a detail from you` : null,
    count('failed') ? `${plural(count('failed'), "post couldn't", "posts couldn't")} be written` : null,
  ].filter(Boolean)
  if (status === 'failed' || status === 'halted') return parts.length ? `Stopped early: ${parts.join(', ')}` : 'The run stopped early'
  return parts.length ? parts.join(', ') : 'Nothing was written'
}

/** What to say about the image a run was asked for, when it has none. Null when there is nothing to say. */
export function agentRunImageNote(run: Pick<AgentRun, 'status' | 'output'>): string | null {
  if (!finished(run.status)) return null
  const image = (run.output as Partial<AgentRunOutput>).image
  if (!image || image.status === 'added') return null
  const why = image.error ? ` ${image.error}` : ''
  return image.status === 'skipped'
    ? `The posts have no image.${why}`
    : `The image couldn't be made, so the drafts are text only.${why} You can add one in the editor.`
}

/**
 * The brief to run again: only the posts that got no draft, so a rerun
 * doesn't write the ready ones twice. All of it when every post is ready.
 */
export function briefForRerun<B extends { platforms: string[]; author_ids?: string[] }>(brief: B, cards: RunCard[]): B {
  const open = cards.filter((card) => card.state !== 'ready')
  if (open.length === 0 || open.length === cards.length) return brief
  const platforms = brief.platforms.filter((platform) => open.some((card) => card.platform === platform))
  const authors = brief.author_ids?.filter((id) => open.some((card) => card.authorId === id))
  return { ...brief, platforms, ...(authors ? { author_ids: authors } : {}) }
}
