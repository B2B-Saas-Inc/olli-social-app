// Run with: node --test extension/test/*.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { MENU, clipBody, resultMessage, isWebAddress } = require('../lib/clip.js');

const page = {
  url: 'https://news.example/story',
  title: 'The story',
  description: 'What happened.',
  site_name: 'News Example',
  image_url: 'https://news.example/og.png',
  canonical_url: 'https://news.example/story',
  selection: 'A line worth quoting',
};
const tab = { id: 7, url: 'https://news.example/story', title: 'Tab title' };

test('offers the three context-menu entries the spec names', () => {
  assert.deepEqual(MENU.map(({ title, contexts }) => [title, contexts[0]]), [
    ['Clip this page to Olli', 'page'],
    ['Clip selection to Olli', 'selection'],
    ['Clip image to Olli', 'image'],
  ]);
});

test('clips the page without a quote, sending what the page says about itself', () => {
  assert.deepEqual(clipBody({ entry: 'page', page, tab, info: { pageUrl: tab.url } }), {
    url: 'https://news.example/story',
    entry: 'page',
    page_metadata: {
      title: 'The story', description: 'What happened.', site_name: 'News Example',
      image_url: 'https://news.example/og.png', canonical_url: 'https://news.example/story',
    },
  });
});

test('makes the selection the quote, trimmed to the Feed limit', () => {
  const long = `  ${'word '.repeat(200)}  `;
  const body = clipBody({ entry: 'selection', page, tab, info: { selectionText: long } });
  assert.equal(body.quote.length, 500);
  assert.equal(body.quote.startsWith('word word'), true);
});

test('makes the clicked image the picture, but only a web address', () => {
  const image = clipBody({ entry: 'image', page, tab, info: { srcUrl: 'https://cdn.example/chart.png' } });
  assert.equal(image.image_url, 'https://cdn.example/chart.png');
  assert.equal(image.quote, undefined);

  const inline = clipBody({ entry: 'image', page, tab, info: { srcUrl: 'data:image/png;base64,AAAA' } });
  assert.equal(inline.image_url, undefined);
});

test('uses the tab when the page cannot be read', () => {
  assert.deepEqual(clipBody({ entry: 'page', page: null, tab, info: { pageUrl: tab.url } }), {
    url: 'https://news.example/story', entry: 'page', page_metadata: { title: 'Tab title' },
  });
});

test('lets the popup leave the selection out and add a note', () => {
  const kept = clipBody({ entry: 'popup', page, tab, note: '  For the SDRs  ' });
  assert.equal(kept.quote, 'A line worth quoting');
  assert.equal(kept.note, 'For the SDRs');

  const left = clipBody({ entry: 'popup', page, tab, quote: null });
  assert.equal(left.quote, undefined);
});

test('the shortcut clips the page with any selection', () => {
  assert.equal(clipBody({ entry: 'shortcut', page, tab }).quote, 'A line worth quoting');
});

test('only web pages can be clipped', () => {
  assert.equal(isWebAddress('https://news.example/a'), true);
  assert.equal(isWebAddress('chrome://extensions'), false);
  assert.equal(isWebAddress('file:///tmp/a.html'), false);
});

test('says where the clip landed, or why it did not', () => {
  const app = 'https://app.ollisocial.com';
  assert.equal(resultMessage({ ok: true, item: { status: 'approved', app_url: `${app}/feed?item=1` } }, app).text, 'Clipped. It is in the feed.');
  assert.equal(resultMessage({ ok: true, item: { status: 'pending' } }, app).text, 'Clipped and sent to an admin for approval.');
  assert.equal(resultMessage({ ok: true, item: { status: 'pending', merged: true } }, app).text, 'Already waiting for approval. Your clip was added to it.');

  const duplicate = resultMessage({ ok: false, status: 409, details: { existing_status: 'approved', app_url: `${app}/feed?item=1` } }, app);
  assert.equal(duplicate.text, 'Already in the feed.');
  assert.equal(duplicate.link, `${app}/feed?item=1`);

  const connect = resultMessage({ ok: false, reason: 'invalid' }, app);
  assert.equal(connect.text, 'Connect your workspace to clip.');
  assert.equal(connect.link, `${app}/settings?tab=integrations`);

  assert.equal(resultMessage({ ok: false, status: 404, code: 'module_disabled' }, app).text, 'The Feed is not turned on for your workspace.');
  assert.equal(resultMessage({ ok: false, status: 422, message: 'Enter a web address.' }, app).text, 'Enter a web address.');
});
