// Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { freshCurrentWorkspace } from './freshWorkspace.ts'

const saved = { id: 'w1', name: 'Durable', logo_url: 'https://api.example.test/old-logo' }
const other = { id: 'w2', name: 'Other', logo_url: null }

test('replaces the saved workspace with its fresh copy when it changed', () => {
  const fresh = { ...saved, logo_url: 'https://api.example.test/new-logo' }

  assert.equal(freshCurrentWorkspace(saved, [other, fresh]), fresh)
})

test('keeps the saved workspace when nothing changed', () => {
  assert.equal(freshCurrentWorkspace(saved, [{ ...saved }]), null)
})

test('keeps the saved workspace when the list does not have it', () => {
  assert.equal(freshCurrentWorkspace(saved, [other]), null)
  assert.equal(freshCurrentWorkspace(null, [other]), null)
})
