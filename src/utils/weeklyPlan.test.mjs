// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { angleLabel, nextPlanLabel, openPosts, planHeadline, planInProgress, postStateLabel, postStateTone, weekLabel, weekRangeLabel } from './weeklyPlan.ts'

const plan = (extra) => ({ id: 'p', week_of: '2026-12-21', status: 'succeeded', summary: null, skipped: null, error: null,
  created_at: '2026-12-21T12:00:00Z', posts: [], ...extra })
const post = (state) => ({ platform: 'linkedin', goal: 'g', angle: 'story', reason: 'r', campaign_id: null, draft_id: null, question: null, state })

test('a plan is in progress while it is planned or a post is being written', () => {
  assert.equal(planInProgress(null), false)
  assert.equal(planInProgress(plan({ status: 'running' })), true)
  assert.equal(planInProgress(plan({ posts: [post('waiting'), post('writing')] })), true)
  assert.equal(planInProgress(plan({ posts: [post('waiting'), post('needs_detail')] })), false)
})

test('the headline says which week and how the plan went', () => {
  assert.equal(planHeadline(plan({ posts: [post('waiting'), post('approved')] }), '2026-12-21'), 'This week: 2 posts planned.')
  assert.equal(planHeadline(plan({ posts: [post('waiting')] }), '2026-12-28'), 'The week of Dec 21: one post planned.')
  assert.equal(planHeadline(plan({ skipped: 'You still have 2 posts waiting.' }), '2026-12-21'), 'This week: You still have 2 posts waiting.')
  assert.equal(planHeadline(plan({ status: 'halted', error: 'Today\'s agent budget is used up.' }), '2026-12-21'),
    'This week: Today\'s agent budget is used up.')
  assert.equal(planHeadline(plan({ status: 'queued' }), '2026-12-21'), 'Olli is planning your week…')
  assert.equal(planHeadline(plan(), '2026-12-21'), 'This week: Olli found nothing new to plan.')
})

test('posts the reader turned down or deleted leave the plan and its count', () => {
  const posts = [post('turned_down'), post('waiting'), post('removed'), post('not_written')]
  assert.deepEqual(openPosts(plan({ posts })).map((p) => p.state), ['waiting', 'not_written'])
  assert.equal(planHeadline(plan({ posts }), '2026-12-21'), 'This week: 2 posts planned.')
  assert.equal(planHeadline(plan({ posts: [post('turned_down')] }), '2026-12-21'),
    'This week: nothing left in the plan. You turned down or deleted every post.')
})

test('labels read plainly', () => {
  assert.equal(postStateLabel('turned_down'), 'Turned down')
  assert.equal(weekLabel('2027-01-04'), 'Jan 4')
  assert.equal(nextPlanLabel('2026-12-28T12:00:00Z', 'America/Chicago'), 'Mon, Dec 28, 6:00 AM')
})

test('angles and week ranges read plainly', () => {
  assert.equal(angleLabel('how_to'), 'How-to')
  assert.equal(angleLabel('behind_the_scenes'), 'Behind the scenes')
  assert.equal(angleLabel('case_study'), 'Case study')
  assert.equal(weekRangeLabel('2026-12-21'), 'Dec 21 – 27')
  assert.equal(weekRangeLabel('2026-12-28'), 'Dec 28 – Jan 3')
})

test('a status colour says whether the reader has something to do', () => {
  assert.equal(postStateTone('waiting'), 'warning')
  assert.equal(postStateTone('needs_detail'), 'warning')
  assert.equal(postStateTone('approved'), 'positive')
  assert.equal(postStateTone('turned_down'), 'negative')
  assert.equal(postStateTone('not_written'), 'negative')
  assert.equal(postStateTone('writing'), 'info')
})
