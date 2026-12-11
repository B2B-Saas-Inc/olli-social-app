// Spec 4.4: the state sentence under each redesigned tab. Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  amplificationSentence, analyticsSentence, campaignsSentence, counted, draftsSentence, inWords, joinWords,
  leaderboardSentence, rankLine, assetPhrase, groupPosts, periodPhrase, aiUsageLine, composeSentence,
} from './tabSentences.ts'

test('writes numbers up to twelve as words', () => {
  assert.equal(inWords(0), 'no')
  assert.equal(inWords(12), 'twelve')
  assert.equal(inWords(13), '13')
  assert.equal(inWords(1500), '1,500')
  assert.equal(counted(1, 'draft'), 'one draft')
  assert.equal(counted(3, 'entry', 'entries'), 'three entries')
  assert.equal(joinWords(['Facebook', 'Instagram', 'Threads']), 'Facebook, Instagram and Threads')
})

test('campaigns say how many there are and how many are active', () => {
  assert.equal(campaignsSentence(1, 1), 'One campaign, and it is active.')
  assert.equal(campaignsSentence(0, 0), 'No campaigns yet.')
  assert.equal(campaignsSentence(3, 2), 'Three campaigns. Two are active.')
  assert.equal(campaignsSentence(4, 4), 'Four campaigns, all active.')
  assert.equal(campaignsSentence(2, 0), 'Two campaigns. None is active.')
})

test('drafts say how many have a publish time', () => {
  assert.equal(draftsSentence(3, 0), 'Three drafts. None has a publish time.')
  assert.equal(draftsSentence(1, 0), 'One draft. It has no publish time.')
  assert.equal(draftsSentence(5, 1), 'Five drafts. One has a publish time.')
  assert.equal(draftsSentence(0, 0), 'No drafts yet.')
})

test('amplification says what is open and whether anyone has joined', () => {
  assert.equal(amplificationSentence(1, 1), 'One request is open. Nobody has joined it yet.')
  assert.equal(amplificationSentence(3, 1), 'Three requests are open. One has nobody on it yet.')
  assert.equal(amplificationSentence(2, 2), 'Two requests are open. Nobody has joined them yet.')
  assert.equal(amplificationSentence(0, 0), 'No requests are open.')
})

test('the leaderboard counts who scored and compares the rank with the last period', () => {
  assert.equal(leaderboardSentence(1, 'current_month'), 'One member has scored this month.')
  assert.equal(leaderboardSentence(0, 'current_week'), 'Nobody has scored this week yet.')
  assert.equal(rankLine(55, 'up', 'current_month'), 'Your rank, with 55 points. Up on last month.')
  assert.equal(rankLine(1, 'same', 'current_week'), 'Your rank, with 1 point. The same as last week.')
  assert.equal(rankLine(900, 'up', 'all_time'), 'Your rank, with 900 points.')
})

test('analytics names the network that carried the reach and the ones with no reading', () => {
  const networks = [
    { name: 'LinkedIn', impressions: 133 }, { name: 'X', impressions: 14 },
    { name: 'Facebook', impressions: null }, { name: 'Instagram', impressions: null }, { name: 'Threads', impressions: null },
  ]
  assert.equal(analyticsSentence(networks, 147),
    'LinkedIn carried 133 of 147 impressions and views. Facebook, Instagram and Threads have no readings yet.')
  assert.equal(analyticsSentence([{ name: 'LinkedIn', impressions: 40 }], 40), 'LinkedIn carried all 40 impressions and views.')
  assert.equal(analyticsSentence([], 0), 'No impressions or views in this period yet.')
})

test('the asset count reads as a phrase, and the period as words', () => {
  assert.equal(assetPhrase({ image: 8, video: 4 }), 'eight images and four videos')
  assert.equal(assetPhrase({ image: 1 }), 'one image')
  assert.equal(assetPhrase({}), 'none yet')
  assert.equal(periodPhrase('last_30_days'), 'in the last 30 days')
  assert.equal(periodPhrase('current_month'), 'this month')
})

test('one post on several networks is one group, totalled over the readings it has', () => {
  const text = 'Choosing between a growth consultant and an agency'
  const posts = [
    { id: 'x', platform: 'twitter', content_preview: text, published_at: '2026-12-09T10:00:00Z', impressions: 4, likes: 1, comments: 1, shares: 0, read: true },
    { id: 'li', platform: 'linkedin', content_preview: `${text} `, published_at: '2026-12-09T09:00:00Z', impressions: 57, likes: 3, comments: 0, shares: 0, read: true },
    { id: 'fb', platform: 'facebook', content_preview: text, published_at: '2026-12-09T09:00:00Z', impressions: 0, likes: 0, comments: 0, shares: 0, read: false },
    { id: 'other', platform: 'linkedin', content_preview: 'Another post', published_at: '2026-12-08T09:00:00Z', impressions: 48, likes: 3, comments: 1, shares: 0, read: true },
  ]
  const groups = groupPosts(posts, (p) => p.read)
  assert.equal(groups.length, 2)
  assert.deepEqual(groups[0].posts.map((p) => p.id), ['li', 'x', 'fb'])
  assert.equal(groups[0].published_at, '2026-12-09T09:00:00Z')
  assert.equal(groups[0].totals.impressions, 61)
  assert.equal(groups[0].totals.rate.toFixed(2), '8.20')
  assert.equal(groupPosts([posts[2]], (p) => p.read)[0].totals, null)
})

test('Compose says where the draft stands, and the AI usage in one line', () => {
  assert.equal(aiUsageLine({ requests: 7, tokens: 39933, limit: 5000 }), 'AI this month: 7 of 5,000 requests, 39,933 tokens.')
  assert.equal(aiUsageLine({ requests: 7, tokens: 1, limit: null }), 'AI this month: 7 requests, 1 token. Your plan has no request limit.')
  assert.equal(aiUsageLine(null), null)
  assert.equal(composeSentence('saved', true), 'Draft saved. Changes save as you type.')
  assert.equal(composeSentence('unsaved', false), "Write once, then adjust each network's version.")
})
