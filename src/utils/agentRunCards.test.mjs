// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { agentRunCards, agentRunHeadline, briefForRerun, plainReason, plainSummary } from './agentRunCards.ts'

const me = 'u1'
const step = (platform, status, error = null) => ({
  id: `${platform}-${status}-${Math.random()}`, agent: 'platform_writer', status, error, platform, author_id: me,
})
const invented = 'No LinkedIn draft passed its checks. Most failed because: It states a fact, number, name or quote ' +
  "that is not in the brief, the sources, the notes or the author's own posts."

test('a finished run gives one card per post, with retries folded into it', () => {
  const run = {
    status: 'succeeded',
    error: null,
    input: { goal: 'g', platforms: ['twitter', 'linkedin'], author_ids: [me] },
    output: {
      summary: '', needs_detail: [], missing: [{ author_id: me, platform: 'linkedin' }],
      drafts: [{ draft_id: 'd1', author_id: me, platform: 'twitter', writer_run_id: 'w', rank: 0.8 }],
    },
    steps: [step('twitter', 'succeeded'), step('linkedin', 'failed', invented), step('linkedin', 'failed', invented),
      { ...step('linkedin', 'succeeded'), agent: 'scheduler' }],
    authors: { [me]: 'Edward White' },
    draft_texts: { d1: 'Growth teams will stop chasing demand.' },
  }
  const cards = agentRunCards(run)

  assert.deepEqual(cards.map((card) => [card.platform, card.state, card.attempts]),
    [['twitter', 'ready', 1], ['linkedin', 'failed', 2]])
  assert.equal(cards[0].text, 'Growth teams will stop chasing demand.')
  assert.equal(cards[0].authorName, 'Edward White')
  assert.match(cards[1].reason, /^Every draft added a fact/)
  assert.equal(agentRunHeadline('succeeded', cards), "1 draft ready, 1 post couldn't be written")
})

test('a running run shows each post waiting, writing or retrying', () => {
  const run = {
    status: 'running',
    error: null,
    input: { goal: 'g', platforms: ['twitter', 'linkedin', 'facebook'], author_ids: [me] },
    output: {},
    steps: [step('twitter', 'running'), step('linkedin', 'failed', invented)],
  }
  const cards = agentRunCards(run)
  assert.deepEqual(cards.map((card) => card.state), ['writing', 'writing', 'waiting'])
  assert.match(cards[1].note, /Trying another angle/)
  const retrying = agentRunCards({ ...run, steps: [...run.steps, step('linkedin', 'running')] })
  assert.match(retrying[1].note, /^Second try/)
  assert.equal(agentRunHeadline('running', cards), 'Writing 3 posts…')
})

test('a question, a deleted draft and a stopped run each say so', () => {
  const base = { input: { goal: 'g', platforms: ['linkedin'], author_ids: [me] }, steps: [] }
  const asked = agentRunCards({
    ...base, status: 'succeeded', error: null,
    output: { drafts: [], missing: [], needs_detail: [{ author_id: me, platform: 'linkedin', question: 'Which city?' }] },
  })
  assert.deepEqual([asked[0].state, asked[0].question], ['question', 'Which city?'])

  const deleted = agentRunCards({
    ...base, status: 'succeeded', error: null, draft_texts: {},
    output: { drafts: [{ draft_id: 'd9', author_id: me, platform: 'linkedin' }], missing: [], needs_detail: [] },
  })
  assert.equal(deleted[0].text, null)

  const stopped = agentRunCards({ ...base, status: 'halted', error: null, output: {} })
  assert.deepEqual([stopped[0].state, stopped[0].reason], ['stopped', 'Agents are stopped.'])
})

test('a brief without author ids matches whoever the writer wrote as', () => {
  const run = {
    status: 'succeeded', error: null, input: { goal: 'g', platforms: ['linkedin'] },
    output: { drafts: [{ draft_id: 'd1', author_id: 'someone', platform: 'linkedin' }], missing: [], needs_detail: [] },
  }
  assert.equal(agentRunCards(run)[0].state, 'ready')
})

test('failure reasons read plainly, and unknown ones pass through', () => {
  assert.match(plainReason(invented), /add a source/i)
  assert.equal(plainReason("No X draft passed its checks. Most failed because: Links you weren't given."),
    "Every draft linked to a page the brief doesn't give.")
  assert.equal(plainReason('The author is not a member of this workspace.'), 'The author is not a member of this workspace.')
  assert.equal(plainReason(null), "The writer couldn't finish this post.")
})

test("the orchestrator's note loses its markdown, markers and draft ids", () => {
  const raw = 'The LinkedIn writer failed twice. --- **Drafted:** - ✅ **Edward on X** — a lesson post. ' +
    '(Draft ID: `564e30b8`) **Still needed:** - ❌ a source.'
  assert.equal(plainSummary(raw), 'The LinkedIn writer failed twice. Drafted: Edward on X — a lesson post. Still needed: a source.')
})

test('a rerun asks again only for the posts without a draft', () => {
  const brief = { goal: 'g', platforms: ['twitter', 'linkedin'], author_ids: [me, 'u2'] }
  const cards = [
    { platform: 'twitter', authorId: me, state: 'ready' }, { platform: 'linkedin', authorId: me, state: 'failed' },
    { platform: 'twitter', authorId: 'u2', state: 'ready' }, { platform: 'linkedin', authorId: 'u2', state: 'ready' },
  ]
  assert.deepEqual(briefForRerun(brief, cards), { goal: 'g', platforms: ['linkedin'], author_ids: [me] })
  const allReady = cards.map((card) => ({ ...card, state: 'ready' }))
  assert.equal(briefForRerun(brief, allReady), brief)
})
