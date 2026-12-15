// Spec 9 and 10: the wording on Goals and the Dashboard. Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { actionHref, attentionSentence, goalStatus, goalsSentence, periodsFor, share, weekDaysLeft, weekOf } from './goals.ts'

const goal = (met, days_left = 3, period = 'week') => ({ met, days_left, period })

test('the opening sentence names the streak, the goals met and the days left', () => {
  const streak = { current_weeks: 2, this_week_counted: true }
  assert.equal(goalsSentence(streak, [goal(true), goal(false), goal(false, 21, 'month')], 3),
    'You have posted two weeks in a row. One of your three goals is met, and the week has three days left.')
  assert.equal(goalsSentence({ current_weeks: 0, this_week_counted: false }, [], 3),
    'You have no streak yet. Add a goal to track what you want to do each week or month.')
  assert.equal(goalsSentence({ current_weeks: 1, this_week_counted: true }, [goal(true)], 0),
    'You have posted this week. Your goal is met, and this is the last day of the week.')
  assert.equal(goalsSentence(undefined, [goal(true), goal(true)], 1), 'Both goals are met, and the week has one day left.')
})

test('a goal shows Met, its days left or its last day', () => {
  assert.equal(goalStatus(goal(true)), 'Met')
  assert.equal(goalStatus(goal(false, 3)), '3 days left')
  assert.equal(goalStatus(goal(false, 1)), '1 day left')
  assert.equal(goalStatus(goal(false, 0)), 'Last day')
})

test('meters stay between empty and full', () => {
  assert.equal(share(147, 250), 0.588)
  assert.equal(share(3, 2), 1)
  assert.equal(share(0, 0), 0)
})

test('impressions goals are monthly', () => {
  assert.deepEqual(periodsFor('reach_impressions'), ['month'])
  assert.deepEqual(periodsFor('publish_posts'), ['week', 'month'])
})

test('weeks end on Sunday in the workspace time zone', () => {
  // Thursday Dec 10, 2026, 23:30 in New York is Friday in UTC.
  const late = new Date('2026-12-11T04:30:00Z')
  assert.equal(weekDaysLeft(late, 'America/New_York'), 3)
  assert.equal(weekDaysLeft(late, 'UTC'), 2)
  assert.equal(weekOf('2026-09-21'), 'Week of Sep 21')
})

test('an action opens its page with its parameters', () => {
  assert.equal(actionHref({ page: 'feed', params: { tab: 'approvals' } }), '/feed?tab=approvals')
  assert.equal(actionHref({ page: 'compose', params: { accounts: 'company' } }), '/compose?accounts=company')
  assert.equal(actionHref({ page: 'drafts', params: {} }), '/drafts')
  assert.equal(actionHref({ page: 'nowhere' }), '/dashboard')
})

test('the Dashboard opens with what needs attention', () => {
  const now = new Date('2026-12-11T15:00:00Z')
  assert.equal(attentionSentence({ failed_posts: [{ platform: 'twitter', failed_at: '2026-12-09T12:00:00Z' }], drafts: { count: 3 }, open_requests: [] }, now),
    'One post failed on X two days ago. Three drafts are saved and not scheduled.')
  assert.equal(attentionSentence({ failed_posts: [], drafts: { count: 0 }, open_requests: [{}] }, now),
    'One amplification request is waiting for you.')
  assert.equal(attentionSentence({ failed_posts: [], drafts: { count: 0 }, open_requests: [] }, now), 'Nothing needs your attention.')
})

test('the Dashboard can leave drafts out of the sentence', () => {
  const now = new Date('2026-12-11T15:00:00Z')
  const without = { drafts: false }
  assert.equal(attentionSentence({ failed_posts: [{ platform: 'twitter', failed_at: '2026-12-09T12:00:00Z' }], drafts: { count: 3 }, open_requests: [] }, now, without),
    'One post failed on X two days ago.')
  assert.equal(attentionSentence({ failed_posts: [], drafts: { count: 10 }, open_requests: [] }, now, without), 'Nothing needs your attention.')
  assert.equal(attentionSentence({ failed_posts: [], drafts: { count: 10 }, open_requests: [{}] }, now, without), 'One amplification request is waiting for you.')
})
