import { test } from 'node:test'
import assert from 'node:assert/strict'
import { applyDisplayEdit, insertMention, toDisplay, mentionIds } from './mentions.ts'

test('manual resolution preserves punctuation and other tags, and editing a name removes its tag', () => {
  const id = '11111111-1111-4111-8111-111111111111'
  const org = '22222222-2222-4222-8222-222222222222'
  const text = 'Jo Lee joins Example.'
  const one = insertMention(text, 0, 6, { id, name: 'Jo Lee' }).markup
  const both = one.replace('Example.', `@[Example](mention:${org}).`)
  assert.equal(toDisplay(both).text, text)
  assert.deepEqual(mentionIds(both), [id, org])
  assert.deepEqual(mentionIds(applyDisplayEdit(both, 'Joe Lee joins Example.', 3)), [org])
})
