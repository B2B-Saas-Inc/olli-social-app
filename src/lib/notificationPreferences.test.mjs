// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  FALLBACK_DEFAULTS,
  parsePreferencesResponse,
  resolvePreferences,
  samePreferences,
  setChannel,
} from './notificationPreferences.ts'

const apiBody = (preferences, defaults = FALLBACK_DEFAULTS) => ({
  data: { id: 'p1', type: 'notification_preference', attributes: { preferences, defaults } },
})

test('reads the saved preferences from the API wrapper, not the wrapper itself', () => {
  const { preferences } = parsePreferencesResponse(
    apiBody({ ...FALLBACK_DEFAULTS, calendar: { in_app: true, slack: false, email: true } })
  )
  assert.deepEqual(preferences.calendar, { in_app: true, slack: false, email: true })
  assert.equal(preferences.data, undefined)
})

test('fills a channel the user never saved from the server defaults', () => {
  const defaults = { ...FALLBACK_DEFAULTS, system: { in_app: false, slack: true, email: true } }
  const { preferences } = parsePreferencesResponse(apiBody({ system: { email: false } }, defaults))
  assert.deepEqual(preferences.system, { in_app: false, slack: true, email: false })
  assert.deepEqual(preferences.amplification, FALLBACK_DEFAULTS.amplification)
})

test('falls back to the built-in defaults for an empty body', () => {
  assert.deepEqual(parsePreferencesResponse({}).preferences, FALLBACK_DEFAULTS)
  assert.deepEqual(resolvePreferences(null), FALLBACK_DEFAULTS)
})

test('ignores keys the page does not show', () => {
  const resolved = resolvePreferences({ unknown: { email: true }, campaign: { pager: true } })
  assert.deepEqual(Object.keys(resolved), ['amplification', 'campaign', 'support', 'calendar', 'system'])
  assert.deepEqual(Object.keys(resolved.campaign), ['in_app', 'slack', 'email'])
})

test('a toggle changes one switch and is seen as a change, toggling back is not', () => {
  const saved = resolvePreferences(FALLBACK_DEFAULTS)
  const toggled = setChannel(saved, 'calendar', 'email', true)
  assert.equal(toggled.calendar.email, true)
  assert.equal(saved.calendar.email, false)
  assert.equal(samePreferences(saved, toggled), false)
  assert.equal(samePreferences(saved, setChannel(toggled, 'calendar', 'email', false)), true)
})
