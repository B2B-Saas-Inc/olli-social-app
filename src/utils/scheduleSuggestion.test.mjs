// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { liveSuggestion, suggestionLine } from './scheduleSuggestion.ts'

const now = new Date('2026-12-18T12:00:00Z')

test('a suggestion counts only while its time is ahead', () => {
  const ahead = { at: '2026-12-22T15:30:00Z', reason: 'Tuesday mornings do best.' }
  assert.equal(liveSuggestion(ahead, now), ahead)
  assert.equal(liveSuggestion({ at: '2026-12-17T15:30:00Z' }, now), null)
  assert.equal(liveSuggestion({}, now), null)
  assert.equal(liveSuggestion({ at: 'soon' }, now), null)
  assert.equal(liveSuggestion(null, now), null)
})

test('the line names the day and time', () => {
  assert.equal(suggestionLine({ at: '2026-12-22T15:30:00Z' }, 'America/Chicago'), 'Olli suggests Tue, Dec 22, 9:30 AM.')
})
