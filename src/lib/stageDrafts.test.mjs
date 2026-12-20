// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { companyAccounts, stageDrafts } from './stageDrafts.ts'
import { resolvePost } from './composer.ts'

const drafts = [
  { id: 'x', platform: 'twitter', content: 'Growth teams will stop buying demand.' },
  { id: 'bsky', platform: 'bluesky', content: 'Activation is where the leak is.' },
  { id: 'li', platform: 'linkedin', content: 'Most growth teams are about to stop buying top-of-funnel demand.' },
]

test('the drafts become one post: LinkedIn holds the original, each other network its own version', () => {
  const { state, draftIds, platforms } = stageDrafts(drafts)
  assert.equal(state.text, 'Most growth teams are about to stop buying top-of-funnel demand.')
  assert.deepEqual(draftIds, ['li', 'x', 'bsky'])
  assert.deepEqual(platforms, ['linkedin', 'twitter', 'bluesky'])
  assert.deepEqual(resolvePost(state, 'twitter').posts, ['Growth teams will stop buying demand.'])
  assert.deepEqual(resolvePost(state, 'bluesky').posts, ['Activation is where the leak is.'])
  assert.equal(state.versions.linkedin, undefined)
  // A network with no draft follows the original.
  assert.deepEqual(resolvePost(state, 'facebook').posts, [state.text])
})

test('an image the agents attached comes along: once on the original, and only a different one on a network', () => {
  const card = { id: 'card', name: 'card.jpg', type: 'image/jpeg', bytes: 1, url: '/card.jpg' }
  const other = { id: 'other', name: 'other.jpg', type: 'image/jpeg', bytes: 1, url: '/other.jpg' }
  const media = new Map([['card', card], ['other', other]])
  const withImage = [
    { ...drafts[0], media_items: [{ asset_id: 'card', alt_text: 'Lisbon is open' }] },
    { ...drafts[1], media_asset_id: 'other' },
    { ...drafts[2], media_items: [{ asset_id: 'card', alt_text: 'Lisbon is open' }] },
  ]
  const { state } = stageDrafts(withImage, media)
  assert.deepEqual(state.media, { ...card, alt: 'Lisbon is open' })
  assert.equal(state.versions.twitter.media, undefined)
  assert.equal(resolvePost(state, 'twitter').media.id, 'card')
  assert.equal(resolvePost(state, 'bluesky').media.id, 'other')
  // A file deleted since is left out, and the post is still staged.
  assert.equal(stageDrafts(withImage, new Map()).state.media, null)
})

test('one draft is just the original, and no drafts is an empty post', () => {
  assert.equal(stageDrafts([drafts[0]]).state.text, 'Growth teams will stop buying demand.')
  assert.deepEqual(stageDrafts([drafts[0]]).state.versions, {})
  assert.deepEqual(stageDrafts([]).draftIds, [])
})

test('company accounts are chosen, never personal ones, and networks without one are named', () => {
  const accounts = [
    { id: 'li-page', platform: 'linkedin', account_type: 'organization' },
    { id: 'li-me', platform: 'linkedin', account_type: 'personal' },
    { id: 'x-me', platform: 'twitter', account_type: 'personal' },
    { id: 'bsky-page', platform: 'bluesky', account_type: 'organization' },
    { id: 'fb-page', platform: 'facebook', account_type: 'organization' },
  ]
  assert.deepEqual(companyAccounts(accounts, ['linkedin', 'twitter', 'bluesky']), {
    ids: ['li-page', 'bsky-page'], missing: ['twitter'],
  })
  const broken = (account) => account.id !== 'bsky-page'
  assert.deepEqual(companyAccounts(accounts, ['bluesky'], broken), { ids: [], missing: ['bluesky'] })
})
