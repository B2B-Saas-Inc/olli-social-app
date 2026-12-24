import { test } from 'node:test'
import assert from 'node:assert/strict'
import { BLANK, conversation, countsLine, parseKeywords, waitsForReply } from './commentCampaigns.ts'

const input = { ...BLANK, message: 'Here:', link_url: 'https://example.com', opening_message: 'Reply YES' }

test('keywords are split, trimmed and not repeated', () => {
  assert.deepEqual(parseKeywords(' Guide, guide ,, link'), ['Guide', 'link'])
})

test('without a reply step the first message holds the link and what is asked', () => {
  assert.deepEqual(conversation({ ...input, asks: ['send', 'like', 'share'] }, 'instagram'), [
    { from: 'you', text: 'Here:\n\nhttps://example.com\n\nIf you can, please like the post, share the post, and send it to a friend.' },
  ])
})

test('asking for a follow adds a checked step on Instagram and only words on Facebook', () => {
  const asks = { ...input, asks: ['follow' as const] }
  assert.equal(waitsForReply(asks, 'instagram'), true)
  assert.equal(conversation(asks, 'instagram').length, 5)
  assert.equal(conversation(asks, 'instagram').at(-1)?.text, 'Here:\n\nhttps://example.com')
  assert.equal(waitsForReply(asks, 'facebook'), false)
  assert.match(conversation(asks, 'facebook')[0]?.text ?? '', /please follow us\.$/)
})

test('the results line leaves out what did not happen', () => {
  assert.equal(countsLine({ commented: 0, delivered: 0, waiting: 0, failed: 0 }), 'No one yet')
  assert.equal(countsLine({ commented: 3, delivered: 2, waiting: 1, failed: 0 }), '3 commented, 2 got the link, 1 waiting')
})
