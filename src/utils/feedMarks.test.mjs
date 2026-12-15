// Spec 6.3 and 16: the Feed card's automation mark and picture alt text. Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { automationMarkText, pictureAlt } from './feedMarks.ts'

test('a posted run says when it went out', () => {
  assert.equal(automationMarkText({ state: 'posted', at: '2026-12-09T15:00:00Z' }, 'UTC'), 'Posted Dec 9 by an automation')
})

test('a scheduled run says for when, or only that it is scheduled', () => {
  assert.equal(automationMarkText({ state: 'scheduled', at: '2026-12-11T09:00:00Z' }, 'UTC'),
    'An automation has already scheduled a post from it for Dec 11')
  assert.equal(automationMarkText({ state: 'scheduled', at: null }), 'An automation has already scheduled a post from it')
})

test('a held run says it waits for approval', () => {
  assert.equal(automationMarkText({ state: 'held', at: null }), 'An automation has written a post from it, waiting for approval')
})

test('the picture alt is the page\'s own, else where it is from', () => {
  assert.equal(pictureAlt({ image_alt: ' A chart of reach ', url: 'https://x.com/a' }), 'A chart of reach')
  assert.equal(pictureAlt({ image_alt: null, site_name: 'The Verge', url: 'https://www.theverge.com/a' }), 'Preview image from The Verge')
  assert.equal(pictureAlt({ url: 'https://www.theverge.com/a' }), 'Preview image from theverge.com')
})
