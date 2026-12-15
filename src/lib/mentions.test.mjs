// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  applyDisplayEdit, displayText, insertMention, mentionIds, mentionQuery, mentionToken, parseMentions,
  rememberMentions, renderMentions, toDisplay, untaggedMentions,
} from './mentions.ts'
import { problemsFor, requirementsFor, splitThread } from './composer.ts'
import { postLength } from './social.ts'

const jane = {
  id: '11111111-1111-4111-8111-111111111111', key: 'user:1', name: 'Jane Smith', kind: 'person', avatar_url: null,
  identities: {
    linkedin_urn: 'urn:li:person:abc', linkedin_name: 'Jane', twitter_handle: 'janes', bluesky_handle: 'jane.bsky.social',
    bluesky_did: 'did:plc:jane', threads_username: 'jane.t', instagram_username: 'jane_ig',
  },
}
const acme = { id: '22222222-2222-4222-8222-222222222222', key: 'company:acme', name: 'Acme [EU]', kind: 'organization', avatar_url: null, identities: { linkedin_urn: 'urn:li:organization:42' } }
rememberMentions([jane, acme])

const tagJane = mentionToken(jane)
const tagAcme = mentionToken(acme)

test('a token escapes brackets in the name and reads back', () => {
  assert.equal(tagAcme, `@[Acme [EU\\]](mention:${acme.id})`)
  assert.deepEqual(parseMentions(`x ${tagAcme}`).map((m) => [m.id, m.name]), [[acme.id, 'Acme [EU]']])
  assert.deepEqual(mentionIds(tagJane, `${tagAcme} ${tagJane}`), [jane.id, acme.id])
  assert.equal(displayText(`Hi ${tagAcme}!`), 'Hi Acme [EU]!')
})

test('each network gets its own tag, and the name where it has none', () => {
  const text = `Thanks ${tagJane} and ${tagAcme}`
  assert.equal(renderMentions('twitter', text), 'Thanks @janes and Acme [EU]')
  assert.equal(renderMentions('threads', text), 'Thanks @jane.t and Acme [EU]')
  assert.equal(renderMentions('instagram', text), 'Thanks @jane_ig and Acme [EU]')
  assert.equal(renderMentions('bluesky', text), 'Thanks @jane.bsky.social and Acme [EU]')
  assert.equal(renderMentions('linkedin', text), 'Thanks Jane and Acme [EU]')
  assert.equal(renderMentions('facebook', text), 'Thanks Jane Smith and Acme [EU]')
  assert.deepEqual(untaggedMentions('twitter', text), ['Acme [EU]'])
  assert.deepEqual(untaggedMentions('linkedin', text), [])
})

test('an unknown profile shows the name kept in its token', () => {
  const stranger = mentionToken({ id: '33333333-3333-4333-8333-333333333333', name: 'Pat' })
  assert.equal(renderMentions('twitter', `Hi ${stranger}`), 'Hi Pat')
})

test('the editor shows names, and typing around a tag keeps it', () => {
  const markup = `Hi ${tagJane}!`
  const shown = toDisplay(markup)
  assert.equal(shown.text, 'Hi Jane Smith!')
  assert.deepEqual(shown.mentions.map((m) => [m.start, m.end]), [[3, 13]])

  assert.equal(applyDisplayEdit(markup, 'Hi Jane Smith! Bye', 18), `Hi ${tagJane}! Bye`)
  assert.equal(applyDisplayEdit(markup, 'Oh, Hi Jane Smith!', 4), `Oh, Hi ${tagJane}!`)
})

test('the caret tells typing beside a tag from typing inside it', () => {
  const markup = `x ${mentionToken({ id: jane.id, name: 'Ann' })}`
  // An A typed just before "Ann" stays outside the tag.
  assert.equal(applyDisplayEdit(markup, 'x AAnn', 3), `x A${mentionToken({ id: jane.id, name: 'Ann' })}`)
  // Typed inside the name, it untags it.
  assert.equal(applyDisplayEdit(markup, 'x AnXn', 5), 'x AnXn')
})

test('a deletion that reaches into a tag removes the whole tag', () => {
  const markup = `Hi ${tagJane}!`
  assert.equal(applyDisplayEdit(markup, 'Hi Jane Smit!', 12), 'Hi !')
  assert.equal(applyDisplayEdit(`${tagJane} ${tagAcme}`, 'Jane Smith ', 11), `${tagJane} `)
})

test('picking a suggestion replaces the typed @query with a tag and a space', () => {
  const markup = `Hello @ja`
  const query = mentionQuery(toDisplay(markup), 9)
  assert.deepEqual(query, { from: 6, query: 'ja' })
  const { markup: next, caret } = insertMention(markup, query.from, 9, jane)
  assert.equal(next, `Hello ${tagJane} `)
  assert.equal(caret, 6 + 'Jane Smith'.length + 1)
  assert.equal(toDisplay(next).text.slice(0, caret), 'Hello Jane Smith ')
})

test('an @ only starts a query at the start of a word', () => {
  assert.equal(mentionQuery(toDisplay('mail me@example'), 15), null)
  assert.deepEqual(mentionQuery(toDisplay('(@'), 2), { from: 1, query: '' })
  assert.deepEqual(mentionQuery(toDisplay('@Jane Sm'), 8), { from: 0, query: 'Jane Sm' })
  assert.equal(mentionQuery(toDisplay('@a\nb'), 4), null)
})

test('length checks count the tag as the network shows it', () => {
  const text = `${tagJane} ${'x'.repeat(270)}`
  assert.ok(text.length > 280)
  assert.deepEqual(problemsFor('twitter', [text], null), [])
  assert.equal(postLength('twitter', renderMentions('twitter', text)), 277)
  assert.deepEqual(problemsFor('bluesky', [text], null), [])
  assert.match(problemsFor('bluesky', [`${text}${'y'.repeat(15)}`], null).join(), /300 characters; this post has 303/)
})

test('a network without an identity for someone notes that the name shows as plain text', () => {
  const tags = requirementsFor('twitter', [`Hi ${tagAcme}`], null).find((r) => r.label === 'Tags')
  assert.equal(tags.status, 'note')
  assert.match(tags.detail, /Acme \[EU\] has no X account saved/)
  assert.equal(requirementsFor('linkedin', [`Hi ${tagAcme}`], null).find((r) => r.label === 'Tags').status, 'ok')
  assert.equal(requirementsFor('twitter', ['No tags here'], null).find((r) => r.label === 'Tags'), undefined)
})

test('a thread never splits inside a tag', () => {
  const text = `${'word '.repeat(54)}${tagJane} ${'more '.repeat(10)}`
  const posts = splitThread(text)
  assert.ok(posts.length > 1)
  for (const post of posts) {
    // Every "@[" that starts a token is still a whole token.
    assert.equal(parseMentions(post).length, (post.match(/@\[/g) ?? []).length)
    assert.ok(postLength('twitter', renderMentions('twitter', post)) <= 280)
  }
  assert.ok(posts.some((post) => post.includes(tagJane)))
})
