// Run with: node --test extension/test/*.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { toNumber, extractImpressions, impressionsFromCardText, snapshotsFromPage } = require('../lib/parsers.js');

test('reads plain and abbreviated numbers', () => {
  assert.equal(toNumber('1,234'), 1234);
  assert.equal(toNumber('1.2K'), 1200);
  assert.equal(toNumber('views'), null);
});

test('reads a personal SSI score, not a comparison or a missing value', () => {
  assert.deepEqual(snapshotsFromPage('/sales/ssi', 'Your Social Selling Index\n71'), [{ type: 'ssi_score', data: { score: 71 } }]);
  assert.deepEqual(snapshotsFromPage('/sales/ssi', 'Industry average\n42'), []);
});

test('finds impressions beside a post urn in a Voyager response and keeps the highest', () => {
  const body = {
    included: [
      { entityUrn: 'urn:li:fsd_socialActivityCounts:urn:li:activity:111', numImpressions: 40 },
      { nested: [{ activityUrn: 'urn:li:activity:111', impressionCount: 55 }] },
      { entityUrn: 'urn:li:member:9', impressionCount: 3 },
      { shareUrn: 'urn:li:share:222', totalImpressions: 7 },
    ],
  };
  assert.deepEqual(extractImpressions(body), [
    { urn: 'urn:li:activity:111', count: 55 },
    { urn: 'urn:li:share:222', count: 7 },
  ]);
});

test('reads a post card impression line but not a sentence that mentions impressions', () => {
  assert.equal(impressionsFromCardText('Great week\n2,051 impressions\nView analytics'), 2051);
  assert.equal(impressionsFromCardText('We got 9,000 impressions last week!'), null);
});

test('reads dashboard tiles on the member analytics pages only', () => {
  const text = 'Analytics\n123\nProfile viewers\n45 search appearances\n1,900\nTotal followers';
  assert.deepEqual(snapshotsFromPage('/dashboard/', text), [
    { type: 'profile_views', data: { count: 123, period: 'last_90_days' } },
    { type: 'search_appearances', data: { count: 45, period: 'last_week' } },
    { type: 'follower_growth', data: { count: 1900 } },
  ]);
  assert.deepEqual(snapshotsFromPage('/in/someone-else/', text), []);
});

test('reports connections separately from followers', () => {
  assert.deepEqual(snapshotsFromPage('/mynetwork/invite-connect/connections/', '512 connections'), [
    { type: 'follower_growth', data: { connection_count: 512 } },
  ]);
});
