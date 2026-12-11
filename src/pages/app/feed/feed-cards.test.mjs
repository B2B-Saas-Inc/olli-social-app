// Spec 6.3 and 18.1, phase 1: Feed pictures show whole, at the card's width and
// their own ratio, never cropped; the grid is auto-fill with a 280px minimum;
// colours come from the design-system tokens only.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'

const here = new URL('.', import.meta.url).pathname
const sources = Object.fromEntries(
  readdirSync(here)
    .filter((name) => name.endsWith('.tsx'))
    .map((name) => [name, readFileSync(join(here, name), 'utf8')]),
)

test('Feed pictures are never cropped', () => {
  for (const [name, source] of Object.entries(sources)) {
    assert.doesNotMatch(source, /object-cover|objectFit:\s*['"]cover/, `${name} crops a picture`)
  }
  const card = sources['FeedCard.tsx']
  assert.match(card, /className="block h-auto w-full\b/, 'the card picture is full width with automatic height')
  assert.match(card, /aspectRatio: ratio/, 'the card reserves the picture\'s space from its recorded size')
  assert.doesNotMatch(card, /overflow-hidden[^\n]*aspectRatio|aspectRatio[^\n]*overflow-hidden/, 'the reserved box must not clip the loaded picture')
  assert.match(card, /No preview image/)
})

test('the card grid is auto-fill with the media card minimum and a 20px gap', () => {
  const page = sources['FeedPage.tsx']
  assert.match(page, /repeat\(auto-fill, minmax\(min\(100%, var\(--olli-size-media-card-min, 280px\)\), 1fr\)\)/)
  assert.match(page, /gap-5/)
})

test('the Feed uses no indigo classes and no raw hex colours', () => {
  for (const [name, source] of Object.entries(sources)) {
    assert.doesNotMatch(source, /\bindigo-\d/, `${name} uses an indigo class`)
    assert.doesNotMatch(source, /#[0-9a-fA-F]{3,8}\b(?![\w-])/, `${name} has a raw hex colour`)
  }
})
