// Runs in the extension's isolated world on every LinkedIn page. LinkedIn is a
// single-page app, so this stays loaded and looks at whatever page is showing.

(function () {
  'use strict';

  const SCAN_EVERY_MS = 4000;
  const SEND_AFTER_MS = 1500;
  const parsers = globalThis.OlliParsers;
  const sent = new Map(); // snapshot key -> last value sent
  let queue = [];
  let timer = null;
  let scanner = null;

  function add(type, data, key) {
    const value = JSON.stringify(data);
    if (sent.get(key) === value) return;
    sent.set(key, value);
    queue.push({ type, data, page_url: location.href.split('?')[0], collected_at: new Date().toISOString() });
    clearTimeout(timer);
    timer = setTimeout(flush, SEND_AFTER_MS);
  }

  function flush() {
    const snapshots = queue;
    queue = [];
    if (!snapshots.length) return;
    try {
      chrome.runtime.sendMessage({ type: 'OLLI_ANALYTICS_DATA', snapshots }, () => void chrome.runtime.lastError);
    } catch (_) {
      // The extension was reloaded or removed; this copy of the script is dead.
      clearInterval(scanner);
    }
  }

  function addImpressions(urn, count) {
    add('post_impressions', { linkedin_post_urn: urn, impression_count: count }, `post:${urn}`);
  }

  window.addEventListener('message', (event) => {
    if (event.source !== window || event.origin !== location.origin) return;
    if (event.data?.source !== 'olli-page') return;
    try {
      parsers.extractImpressions(JSON.parse(event.data.body)).forEach(({ urn, count }) => addImpressions(urn, count));
    } catch (_) {
      // Not JSON.
    }
  });

  function scan() {
    if (document.visibilityState !== 'visible' || !document.body) return;

    document.querySelectorAll('[data-urn*="urn:li:activity:"]').forEach((card) => {
      const count = parsers.impressionsFromCardText(card.innerText);
      if (count) addImpressions(card.getAttribute('data-urn'), count);
    });

    const main = document.querySelector('main') || document.body;
    const path = location.pathname;
    if (/^\/(analytics|dashboard|me\/|mynetwork\/)/.test(path)) {
      parsers.snapshotsFromPage(path, main.innerText).forEach(({ type, data }) => {
        add(type, data, `${type}:${Object.keys(data).join(',')}`);
      });
    }
  }

  scanner = setInterval(scan, SCAN_EVERY_MS);
})();
