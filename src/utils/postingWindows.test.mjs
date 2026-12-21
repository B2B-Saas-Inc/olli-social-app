// Spec 8.5: the app warns next to the time picker, in the workspace's time zone,
// and says when the server will refuse. Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { clock, dayLabel, fromTimeInput, outsideNotice, toTimeInput, wallClock, windowAt } from './postingWindows.ts'

const morning = {
  id: 'w1', name: 'Morning', start_minute: 540, end_minute: 720, days: [0, 1, 2, 3, 4], timing_mode: 'fixed_times',
  fixed_times: [570, 660], max_posts: null, min_gap_minutes: null, platforms: ['linkedin', 'twitter'], team_id: null,
  team_name: null, position: 0, sentence: '', open_to_you: true,
}
const leadership = { ...morning, id: 'w2', name: 'Leaders', start_minute: 600, team_id: 't1', open_to_you: false }
const NY = 'America/New_York'

test('reads times in the workspace time zone, across the clock change', () => {
  // 14:30 UTC is 9:30 AM in New York in January and 10:30 AM in July.
  assert.deepEqual(wallClock(new Date('2027-01-04T14:30:00Z'), NY), { weekday: 0, minute: 570, ymd: '2027-01-04' })
  assert.equal(wallClock(new Date('2027-07-05T14:30:00Z'), NY).minute, 630)
  // Sunday evening in New York is already Monday in UTC.
  assert.equal(wallClock(new Date('2027-01-04T02:00:00Z'), NY).weekday, 6)
})

test('finds the window a time falls in for the post and its author', () => {
  assert.equal(windowAt([morning], new Date('2027-01-04T14:30:00Z'), NY, ['linkedin'])?.name, 'Morning')
  assert.equal(windowAt([morning], new Date('2027-01-04T14:30:00Z'), NY, ['linkedin', 'facebook']), null)
  assert.equal(windowAt([morning], new Date('2027-01-09T14:30:00Z'), NY, ['linkedin']), null, 'Saturday')
  assert.equal(windowAt([morning], new Date('2027-01-04T17:00:00Z'), NY, ['linkedin']), null, 'noon is the end, outside')
  assert.equal(windowAt([leadership], new Date('2027-01-04T15:30:00Z'), NY, ['linkedin']), null, 'not my team')
})

test('words the 8.5 outcome for each policy', () => {
  const evening = new Date('2027-01-05T01:00:00Z')
  assert.deepEqual(outsideNotice([morning], evening, NY, ['linkedin'], 'warn', false),
    { text: 'This time is outside your posting windows. It will still be scheduled.', refused: false })
  assert.equal(outsideNotice([morning], evening, NY, ['linkedin'], 'admins_only', false)?.refused, true)
  assert.equal(outsideNotice([morning], evening, NY, ['linkedin'], 'admins_only', true)?.refused, false)
  assert.equal(outsideNotice([morning], evening, NY, ['linkedin'], 'block', true)?.refused, true)
  assert.equal(outsideNotice([morning], new Date('2027-01-04T14:30:00Z'), NY, ['linkedin'], 'block', false), null)
  assert.equal(outsideNotice([], evening, NY, ['linkedin'], 'block', false), null, 'no windows, any time')
})

test('formats and parses clock times', () => {
  assert.equal(clock(540), '9 AM')
  assert.equal(clock(570), '9:30 AM')
  assert.equal(clock(720), '12 PM')
  assert.equal(clock(0, true), '12:00 AM')
  assert.equal(toTimeInput(570), '09:30')
  assert.equal(fromTimeInput('13:45'), 825)
  assert.equal(fromTimeInput('25:00'), null)
})

test('walks weeks from Monday and labels them', async () => {
  const { addDays, mondayOf, weekLabel } = await import('./postingWindows.ts')
  assert.equal(mondayOf('2026-12-10'), '2026-12-07')
  assert.equal(mondayOf('2026-12-13'), '2026-12-07', 'Sunday belongs to the week before')
  assert.equal(addDays('2026-12-28', 6), '2027-01-03')
  assert.equal(weekLabel('2026-12-07'), 'Dec 7 to 13, 2026')
  assert.equal(weekLabel('2026-12-28'), 'Dec 28 to Jan 3, 2027')
})

test('says the state sentence of spec 8.2', async () => {
  const { stateSentence } = await import('./postingWindows.ts')
  const now = new Date('2026-12-10T15:00:00Z') // Thursday 10 AM in New York
  assert.equal(stateSentence(3, 1, new Date('2026-12-10T19:15:00Z'), now, NY),
    'Three posting windows are set. One post is scheduled this week. The next open slot is today at 2:15 PM.')
  assert.equal(stateSentence(1, 0, new Date('2026-12-11T14:30:00Z'), now, NY),
    'One posting window is set. No posts are scheduled this week. The next open slot is tomorrow at 9:30 AM.')
  assert.match(stateSentence(2, 4, new Date('2026-12-14T14:30:00Z'), now, NY), /Four posts are scheduled this week\. The next open slot is Monday at 9:30 AM\.$/)
  assert.equal(stateSentence(0, 2, null, now, NY), 'No posting windows are set, so a post can go out at any time.')
})

test('reads set times as people type them', async () => {
  const { parseTimes } = await import('./postingWindows.ts')
  assert.deepEqual(parseTimes('9:30 AM, 11:00 AM'), [570, 660])
  assert.deepEqual(parseTimes('13:45; 9'), [540, 825])
  assert.deepEqual(parseTimes('12 pm, 12:15 am'), [15, 720])
  assert.deepEqual(parseTimes(''), [])
  assert.equal(parseTimes('9:75'), null)
  assert.equal(parseTimes('soon'), null)
})

test('warns in the editor as spec 8.3 says, and only a backwards window blocks', async () => {
  const { draftWarnings } = await import('./postingWindows.ts')
  const draft = { name: 'Midday', start_minute: 660, end_minute: 900, days: [0], timing_mode: 'fixed_times', fixed_times: [960], platforms: [] }
  assert.deepEqual(draftWarnings(draft, [morning]).map((w) => w.message), [
    'This overlaps Morning. Where two windows overlap, the one that starts first takes the post.',
    'A set time falls outside these hours and is ignored.',
    'No network can post in this window yet.',
  ])
  assert.deepEqual(draftWarnings({ ...morning, id: 'w1' }, [morning]), [], 'a window does not overlap itself')
  assert.deepEqual(draftWarnings({ ...draft, end_minute: 600 }, []), [{ message: 'The end time is not after the start time.', blocking: true }])
})

test('the grid shows 8 AM to 7 PM, widened for early and late windows', async () => {
  const { gridHours } = await import('./postingWindows.ts')
  assert.deepEqual(gridHours([morning], []), { from: 8, to: 19 })
  assert.deepEqual(gridHours([{ ...morning, start_minute: 390, end_minute: 1290 }], []), { from: 6, to: 22 })
  assert.deepEqual(gridHours([], [1400]), { from: 8, to: 24 })
})

test('dayLabel names the weekday, date and year of one day', () => {
  assert.equal(dayLabel('2026-12-21'), 'Mon, Dec 21, 2026')
  assert.equal(dayLabel('2027-01-01'), 'Fri, Jan 1, 2027')
})
