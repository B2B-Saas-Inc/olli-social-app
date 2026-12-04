// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { beforeEach, test } from 'node:test'
import assert from 'node:assert/strict'
import { rememberLinkedPath, takeLinkedPath } from './linkedPath.ts'

const items = new Map()
globalThis.sessionStorage = {
  getItem: (key) => items.get(key) ?? null,
  setItem: (key, value) => items.set(key, String(value)),
  removeItem: (key) => items.delete(key),
}
beforeEach(() => items.clear())

test('a link that names its workspace is returned to once', () => {
  rememberLinkedPath({ pathname: '/compose', search: '?draft=d1&workspace=w1' })

  assert.equal(takeLinkedPath(), '/compose?draft=d1&workspace=w1')
  assert.equal(takeLinkedPath(), null)
})

test('a page without one is not remembered, and does not replace a link', () => {
  rememberLinkedPath({ pathname: '/billing', search: '?workspace=w1' })
  rememberLinkedPath({ pathname: '/login', search: '' })
  rememberLinkedPath({ pathname: '/settings', search: '?tab=team' })

  assert.equal(takeLinkedPath(), '/billing?workspace=w1')
})
