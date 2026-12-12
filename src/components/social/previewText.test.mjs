// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { firstUrl, linkHost, previewSegments, seeMoreCut } from './previewText.ts'

test('networks that show the whole post have no cut', () => {
  const long = 'word '.repeat(200)
  for (const platform of ['twitter', 'bluesky', 'threads', null]) assert.equal(seeMoreCut(long, platform), null)
})

test('LinkedIn cuts long text at a word near 210 characters', () => {
  const text = 'abcd '.repeat(80)
  const cut = seeMoreCut(text, 'linkedin')
  assert.ok(cut !== null && cut <= 210 && cut > 190)
  assert.equal(text[cut], ' ')
})

test('LinkedIn cuts after the third line even when the text is short', () => {
  const text = 'one\ntwo\nthree\nfour'
  assert.equal(text.slice(0, seeMoreCut(text, 'linkedin')), 'one\ntwo\nthree')
})

test('short text on LinkedIn is shown whole', () => {
  assert.equal(seeMoreCut('A short post.\nTwo lines.', 'linkedin'), null)
})

test('Instagram cuts captions at 125 characters', () => {
  const cut = seeMoreCut('x'.repeat(300), 'instagram')
  assert.equal(cut, 125)
})

test('links, hashtags and mentions are link runs; punctuation is not', () => {
  const segments = previewSegments('Read https://olli.example/post. Then #growth and @olli!')
  assert.deepEqual(segments.filter((s) => s.kind === 'link').map((s) => s.text), ['https://olli.example/post', '#growth', '@olli'])
  assert.equal(segments.map((s) => s.text).join(''), 'Read https://olli.example/post. Then #growth and @olli!')
})

test('an email address is not a mention', () => {
  assert.deepEqual(previewSegments('mail me@example.com').filter((s) => s.kind === 'link'), [])
})

test('firstUrl and linkHost', () => {
  assert.equal(firstUrl('See https://www.example.com/a?b=1, then more'), 'https://www.example.com/a?b=1')
  assert.equal(firstUrl('no link'), null)
  assert.equal(linkHost('https://www.example.com/a'), 'example.com')
  assert.equal(linkHost('not a url'), 'not a url')
})
