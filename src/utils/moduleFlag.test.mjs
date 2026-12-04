// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { readModuleFlag, routeFlagState } from './moduleFlag.ts'

const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8')

// A direct load: workspaces loaded, one selected, its plan features fetched.
const resolved = {
  workspaceSlug: 'acme',
  workspacesLoading: false,
  hasWorkspaces: true,
  featuresFetched: true,
}
// Before that, readModuleFlag has nothing to go on and answers false.
const unread = readModuleFlag('social_inbox', null)

test('reads as off before anything has loaded', () => {
  assert.equal(unread, false)
})

test('waits while the workspace list loads', () => {
  const state = routeFlagState({
    workspaceSlug: '', workspacesLoading: true, hasWorkspaces: false, featuresFetched: false, enabled: unread,
  })
  assert.equal(state, 'loading')
})

test('waits for a workspace to be selected from a loaded list', () => {
  const state = routeFlagState({ ...resolved, workspaceSlug: '', featuresFetched: false, enabled: unread })
  assert.equal(state, 'loading')
})

test('waits for the plan features of the selected workspace', () => {
  assert.equal(routeFlagState({ ...resolved, featuresFetched: false, enabled: unread }), 'loading')
})

test('opens a route whose flag is on', () => {
  const enabled = readModuleFlag('social_inbox', { social_inbox: true })
  assert.equal(routeFlagState({ ...resolved, enabled }), 'on')
})

test('closes a route whose flag is off or missing', () => {
  for (const flags of [{ social_inbox: false }, {}]) {
    const enabled = readModuleFlag('social_inbox', flags)
    assert.equal(routeFlagState({ ...resolved, enabled }), 'off')
  }
})

test('closes the route when there is no workspace at all', () => {
  const state = routeFlagState({
    workspaceSlug: '', workspacesLoading: false, hasWorkspaces: false, featuresFetched: false, enabled: unread,
  })
  assert.equal(state, 'off')
})

test('closes the route when plan features failed', () => {
  assert.equal(routeFlagState({ ...resolved, enabled: unread }), 'off')
})

test('hides a gated sidebar item rather than locking it', () => {
  const sidebar = read('../components/layout/Sidebar.tsx')
  assert.match(sidebar, /if \(!enabled\) return null/)
  assert.doesNotMatch(sidebar, /Lock|\/billing'\)/)
})

test('is what flagged routes decide with', () => {
  assert.match(read('../components/auth/FlaggedRoute.tsx'), /useRouteFlag\(flag\)/)
  assert.match(read('../hooks/usePlanFeatures.ts'), /featuresFetched: isFetched/)
})
