// Spec 7.1 and 7.2: the Automations page's wording. Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { lastRunLine, runOutcome, runProgress, sentenceFor, stateSentence } from './automations.ts'

test('the state sentence counts automations that are on and this month\'s runs', () => {
  assert.equal(stateSentence(2, 1, 3), 'One of two automations is on. 3 runs this month.')
  assert.equal(stateSentence(2, 2, 1), 'Both automations are on. 1 run this month.')
  assert.equal(stateSentence(2, 0, 0), 'Neither automation is on. 0 runs this month.')
  assert.equal(stateSentence(5, 3, 12), 'Three of five automations are on. 12 runs this month.')
  assert.equal(stateSentence(1, 1, 0), 'Your automation is on. 0 runs this month.')
  assert.equal(stateSentence(0, 0, 0), 'No automations yet.')
})

const blog = {
  trigger_type: 'rss_item', feedName: 'GrowthCast blog', templateName: 'Article card',
  campaignTitle: 'Find the Growth Constraint First', promptCount: 3, prompt_mode: 'rotate',
  platforms: ['linkedin', 'twitter'], schedule_mode: 'next_open_slot', hold_for_approval: false,
}

test('the sentence matches the server\'s, step by step', () => {
  assert.equal(
    sentenceFor(blog),
    'When a new item appears in GrowthCast blog, make an image from the Article card template, write a post from ' +
      'Find the Growth Constraint First using each of its 3 prompts in turn, attach the image, and schedule it on ' +
      'LinkedIn and X at the next open slot on the calendar.',
  )
  assert.equal(
    sentenceFor({ ...blog, trigger_type: 'webhook', promptCount: 1, platforms: ['linkedin'], hold_for_approval: true }),
    'When a webhook arrives, make an image from the Article card template, write a post from Find the Growth ' +
      'Constraint First using its prompt, attach the image, and hold it for approval before it goes to LinkedIn.',
  )
  assert.match(sentenceFor({ ...blog, feedName: null, templateName: null, campaignTitle: null, platforms: [] }),
    /in the chosen feed, make an image from the chosen template, write a post from the chosen campaign.*the chosen accounts/)
  assert.match(sentenceFor({ ...blog, prompt_mode: 'first' }), /using its first prompt only/)
  assert.match(sentenceFor({ ...blog, schedule_mode: 'next_weekday_9am' }), /at 9:00 AM the next weekday\.$/)
  assert.match(sentenceFor({ ...blog, schedule_mode: 'immediately' }), /post it on LinkedIn and X straight away\.$/)
  // Agents never publish: their posts always wait for an admin.
  assert.match(sentenceFor({ ...blog, writer: 'agents', schedule_mode: 'immediately' }),
    /have agents write a post from Find the Growth Constraint First, attach the image, and hold it for approval before it goes to LinkedIn and X\.$/)
})

test('a list row says when it last ran, or that it has not', () => {
  assert.equal(lastRunLine('2026-12-10T15:00:00Z', 3, 'America/New_York'), 'Last ran Dec 10 · 3 runs')
  assert.equal(lastRunLine('2026-12-10T15:00:00Z', 1, 'America/New_York'), 'Last ran Dec 10 · 1 run')
  assert.equal(lastRunLine(null, 0), 'No runs yet')
})

const run = { status: 'scheduled', test: false, scheduled_for: '2026-12-11T14:30:00Z', failed_step: null, error: null, platforms: ['linkedin', 'twitter'], created_at: '2026-12-10T15:00:00Z' }

test('a run says what it produced, or the step that stopped it and why', () => {
  const tz = 'America/New_York'
  assert.equal(runOutcome(run, tz), 'Scheduled for Dec 11, 9:30 AM on LinkedIn and X')
  assert.equal(runProgress(run, tz), 'Dec 10 · image made, post written')
  assert.equal(runOutcome({ ...run, status: 'held' }, tz), 'Waiting for approval in Drafts')
  assert.equal(runOutcome({ ...run, status: 'drafted', test: true }, tz), 'Test: saved as a draft, nothing scheduled')
  assert.equal(runProgress({ ...run, status: 'drafted', test: true }, tz), 'Dec 10 · test · image made, post written')
  assert.equal(
    runOutcome({ ...run, status: 'drafted', error: 'No open slot in the next 14 days, so the post is waiting in Drafts.' }, tz),
    'Saved as a draft. No open slot in the next 14 days, so the post is waiting in Drafts.',
  )
  assert.equal(
    runOutcome({ ...run, status: 'failed', failed_step: 3, error: 'The campaign returned no post.' }, tz),
    'Stopped at step 3 (Write the post): The campaign returned no post.',
  )
  assert.equal(runProgress({ ...run, status: 'failed', failed_step: 3 }, tz), 'Dec 10 · image made')
})
