// Spec 6.3 and 18.1, phase 1: Feed pictures show whole, never cropped, in a box every
// card shares so rows line up (owner's request, 2026-12-24); the grid is auto-fill with a 280px minimum;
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
  assert.match(card, /aspect-\[4\/3\]/, 'every picture box has the same shape')
  assert.match(card, /className="block h-full w-full[^"]*\bobject-contain\b/, 'the picture is shown whole inside the box')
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
