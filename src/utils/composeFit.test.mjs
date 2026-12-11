// Spec 5.3: each network shows whether the text fits its limit. Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mediaNeed, textFit } from './composeFit.ts'

test('shows the length against the limit, and flags a post that is too long', () => {
  const text = 'a'.repeat(181)
  assert.deepEqual(textFit('linkedin', [text], 3000), { label: '181 of 3,000', ratio: 181 / 3000, over: false })
  assert.equal(textFit('twitter', [text], 280).label, '181 of 280')
  const long = textFit('bluesky', ['b'.repeat(320)], 300)
  assert.equal(long.over, true)
  assert.equal(long.ratio, 1)
})

test('an X thread is labelled by its posts, and over if any post is', () => {
  const fit = textFit('twitter', ['short', 'c'.repeat(300)], 280)
  assert.equal(fit.label, 'Thread of 2')
  assert.equal(fit.over, true)
})

test('X counts a link as 23 characters', () => {
  assert.equal(textFit('twitter', ['https://example.com/a-very-long-path-that-goes-on'], 280).label, '23 of 280')
})

test('Instagram and YouTube say what they need when there is no file', () => {
  assert.equal(mediaNeed('instagram', 0), 'Needs an image or video')
  assert.equal(mediaNeed('youtube', 0), 'Needs a video')
  assert.equal(mediaNeed('instagram', 1), null)
  assert.equal(mediaNeed('linkedin', 0), null)
})
