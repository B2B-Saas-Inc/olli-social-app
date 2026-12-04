// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { isChunkLoadError, shouldClearError } from './errorRecovery.ts'

const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8')

test('recognises a failed page file in each browser', () => {
  for (const message of [
    'Failed to fetch dynamically imported module: https://app.ollisocial.com/assets/HelpPage-abc.js',
    'error loading dynamically imported module: https://app.ollisocial.com/assets/HelpPage-abc.js',
    'Importing a module script failed.',
    "'text/html' is not a valid JavaScript MIME type.",
    'Unable to preload CSS for /assets/HelpPage-abc.css',
  ]) {
    assert.equal(isChunkLoadError(new TypeError(message)), true, message)
  }
})

test('leaves other errors to the ordinary fallback', () => {
  assert.equal(isChunkLoadError(new ReferenceError('notifications is not defined')), false)
  assert.equal(isChunkLoadError(new TypeError('Failed to fetch')), false)
  assert.equal(isChunkLoadError('Importing a module script failed.'), false)
  assert.equal(isChunkLoadError(undefined), false)
})

test('clears a shown error when the visitor navigates', () => {
  assert.equal(shouldClearError({ hasError: true, resetKey: 'a' }, { hasError: true, resetKey: 'b' }), true)
})

test('keeps a shown error while the location stays the same', () => {
  assert.equal(shouldClearError({ hasError: true, resetKey: 'a' }, { hasError: true, resetKey: 'a' }), false)
})

// A page that fails to load throws in the render that carries the new location.
test('keeps an error raised by the navigation itself', () => {
  assert.equal(shouldClearError({ hasError: false, resetKey: 'a' }, { hasError: true, resetKey: 'b' }), false)
})

test('is mounted around the routes and inside both layouts', () => {
  for (const [file, child] of [
    ['../App.tsx', '<Routes>'],
    ['../components/layout/AppLayout.tsx', '<Outlet />'],
    ['../pages/superadmin/SuperadminLayout.tsx', '<Outlet />'],
  ]) {
    const source = read(file)
    const start = source.indexOf('<RouteErrorBoundary>')
    const end = source.indexOf('</RouteErrorBoundary>')
    assert.ok(start !== -1 && source.slice(start, end).includes(child), `${file} does not wrap ${child}`)
  }
})
