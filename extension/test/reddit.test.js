// Run with: node --test extension/test/*.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { detect, insightsUrl, parseCount, parseInsights, combine, postBody, resultMessage } = require('../lib/reddit.js');

const POST_URL = 'https://www.reddit.com/r/LearnFinnish/comments/1yqhb9a/some_quick_cheatsheets/';
const tokens = (...texts) => texts.map((text) => (typeof text === 'string' ? { text } : text));

// Post Insights as Reddit shows it, in reading order.
const PAGE = tokens(
  'Home', 'Post Insights', 'r/LearnFinnish', '•', '19 hr. ago', 'Some quick cheatsheets',
  'Reach', 'Views', '18K', '+534', 'Views for the first 48 hours', '2k', '1k', '0', 'Dec 22', '06:00',
  'Top countries by views', 'Finland', '76.6%', 'United States', '6.1%', 'Germany', '1.8%', 'Other', '15.4%',
  'Engagement', 'Upvotes', '242', '+5', 'Upvote Ratio', '98%', 'Comments', '10',
  'Top Comments', 'Kiitos!', '31', 'Upvotes', '7', 'View all 10 comments', 'Shares', '46', 'Reposts', '1', 'Awards', '1',
  'View award details', 'Contribute to similar communities', 'r/Finland', '900K',
);

test('knows a Reddit post and its insights page, and nothing else', () => {
  assert.deepEqual(detect(`${POST_URL}?utm_source=share`), { id: '1yqhb9a', kind: 'post', url: POST_URL });
  assert.equal(detect('https://old.reddit.com/r/a/comments/1yqhb9a/x/').url, 'https://www.reddit.com/r/a/comments/1yqhb9a/x/');
  assert.deepEqual(detect(insightsUrl('1yqhb9a')), { id: '1yqhb9a', kind: 'insights', url: 'https://www.reddit.com/comments/1yqhb9a/' });
  for (const other of ['https://www.reddit.com/r/LearnFinnish/', 'https://reddit.com.evil.example/r/a/comments/1/', 'nonsense', undefined]) {
    assert.equal(detect(other), null);
  }
});

test('reads every number by its label', () => {
  assert.deepEqual(parseInsights(PAGE), {
    views: 18000, upvotes: 242, upvote_ratio: 98, comments: 10, shares: 46, reposts: 1, awards: 1,
    top_countries: [{ name: 'Finland', percent: 76.6 }, { name: 'United States', percent: 6.1 }, { name: 'Germany', percent: 1.8 }],
  });
});

test('prefers the exact figure behind a shortened one', () => {
  assert.equal(parseInsights(tokens('Views', { text: '18K', number: 18234 })).views, 18234);
});

test('skips the change today, even where it comes first, and joins split units', () => {
  assert.equal(parseInsights(tokens('Views', '+534', '18K')).views, 18000);
  assert.deepEqual(parseInsights(tokens('Views', '1.2', 'M', 'Upvote Ratio', '98', '%')), { views: 1200000, upvote_ratio: 98 });
});

test('leaves a number out rather than taking the next label’s', () => {
  assert.deepEqual(parseInsights(tokens('Views', 'Upvotes', '5')), { upvotes: 5 });
  assert.deepEqual(parseInsights([]), {});
  assert.deepEqual(parseInsights(null), {});
});

test('counts what Reddit writes', () => {
  assert.deepEqual(['1,234', '18K', '1.5m', '0', '19 hr. ago', '', '06:00'].map(parseCount), [1234, 18000, 1500000, 0, null, null, null]);
});

test('fills in public upvotes and comments when insights cannot be read', () => {
  assert.deepEqual(combine({ upvotes: '242', comments: '10' }, {}), { upvotes: 242, comments: 10 });
  assert.equal(combine({ upvotes: '240' }, { upvotes: 242 }).upvotes, 242);
  assert.deepEqual(combine(null, {}), {});
});

test('sends the chosen workspace and profile, and only the address of this post', () => {
  const address = detect(insightsUrl('1yqhb9a'));
  const chosen = { address, metrics: { views: 1 }, workspaceId: 'w1', authorType: 'organization', amplify: true };
  assert.deepEqual(postBody({ ...chosen, post: { url: POST_URL, title: 'T', author: 'someone' } }), {
    url: POST_URL, workspace_id: 'w1', author_type: 'organization', amplify: true, metrics: { views: 1 }, title: 'T',
  });
  assert.equal(postBody({ ...chosen, post: { url: 'https://www.reddit.com/r/a/comments/other/' } }).url, address.url);
});

test('says where the post went', () => {
  const added = (item) => resultMessage({ ok: true, item: { created: true, ...item } }, 'Acme').text;
  assert.equal(added({ feed_status: 'approved', amplified: true }), 'Added to Acme. It is in analytics, in the Feed and out for amplification.');
  assert.equal(added({ feed_status: 'pending' }), 'Added to Acme. It is in analytics. An admin reviews it before it shows in the Feed.');
  assert.equal(resultMessage({ ok: true, item: { created: false } }, 'Acme').text, 'Numbers updated in Acme.');
  assert.equal(resultMessage({ ok: false, message: 'Only workspace admins can add a company post.' }).text, 'Only workspace admins can add a company post.');
});
