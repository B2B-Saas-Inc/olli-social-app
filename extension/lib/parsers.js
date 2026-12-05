// Pure functions that turn LinkedIn data into Olli snapshots. Loaded as a
// content script (globalThis.OlliParsers) and required by test/parsers.test.js.
// The page-text rules assume LinkedIn is displayed in English.

(function (root) {
  'use strict';

  const POST_URN = /urn:li:(activity|ugcPost|share):\d+/;
  const IMPRESSION_KEYS = ['impressionCount', 'numImpressions', 'totalImpressions', 'impression_count'];
  const NUMBER = String.raw`(\d[\d,.]*\s?[KM]?)`;

  function toNumber(text) {
    const match = String(text).trim().match(/^(\d[\d,.]*)\s?([KM])?$/i);
    if (!match) return null;
    const scale = { k: 1_000, m: 1_000_000 }[(match[2] || '').toLowerCase()];
    const digits = scale ? match[1].replace(/,/g, '') : match[1].replace(/[,.]/g, '');
    const value = Number(digits) * (scale || 1);
    return Number.isFinite(value) ? Math.round(value) : null;
  }

  // Walks a Voyager API response for impression counts that sit beside a post URN.
  function extractImpressions(data) {
    const best = new Map();

    function walk(node) {
      if (!node || typeof node !== 'object') return;
      if (Array.isArray(node)) {
        node.forEach(walk);
        return;
      }

      const key = IMPRESSION_KEYS.find((k) => Number(node[k]) > 0);
      if (key) {
        const text = Object.values(node).find((v) => typeof v === 'string' && POST_URN.test(v));
        if (text) {
          const urn = text.match(POST_URN)[0];
          best.set(urn, Math.max(best.get(urn) || 0, Number(node[key])));
        }
      }

      Object.values(node).forEach(walk);
    }

    walk(data);
    return [...best].map(([urn, count]) => ({ urn, count }));
  }

  // "1,234 impressions" on its own line inside a post card.
  function impressionsFromCardText(text) {
    const pattern = new RegExp(`^${NUMBER} impressions?$`, 'i');
    for (const line of lines(text)) {
      const match = line.match(pattern);
      if (match) return toNumber(match[1]);
    }
    return null;
  }

  function lines(text) {
    return String(text || '').split('\n').map((line) => line.trim()).filter(Boolean);
  }

  // A dashboard tile reads "123" then "Profile viewers", or "123 profile views".
  function tileValue(all, label) {
    const inline = new RegExp(`^${NUMBER} ${label}$`, 'i');
    const alone = new RegExp(`^${label}$`, 'i');

    for (let i = 0; i < all.length; i += 1) {
      const match = all[i].match(inline);
      if (match) return toNumber(match[1]);
      if (alone.test(all[i])) {
        const value = toNumber(all[i - 1] ?? '') ?? toNumber(all[i + 1] ?? '');
        if (value !== null) return value;
      }
    }
    return null;
  }

  function isOwnAnalyticsPage(path) {
    return /^\/(analytics|dashboard|me\/profile-views)(\/|$)/.test(path);
  }

  // Returns snapshots for the member's own analytics and network pages.
  function snapshotsFromPage(path, text) {
    const all = lines(text);
    const found = [];
    const add = (type, data) => found.push({ type, data });

    if (/^\/sales\/ssi\/?$/.test(path)) {
      // Ignore industry/team averages and component scores.
      const score = tileValue(all, '(?:your |current )?social selling index');
      if (Number.isInteger(score) && score <= 100) add('ssi_score', { score });
    }

    if (isOwnAnalyticsPage(path)) {
      const views = tileValue(all, 'profile (?:views|viewers)');
      if (views !== null) add('profile_views', { count: views, period: 'last_90_days' });

      const searches = tileValue(all, 'search appearances');
      if (searches !== null) add('search_appearances', { count: searches, period: 'last_week' });

      const followers = tileValue(all, '(?:total )?followers');
      if (followers !== null) add('follower_growth', { count: followers });
    }

    if (path.startsWith('/mynetwork/invite-connect/connections')) {
      const connections = tileValue(all, 'connections');
      if (connections !== null) add('follower_growth', { connection_count: connections });
    }

    return found;
  }

  const api = { toNumber, extractImpressions, impressionsFromCardText, snapshotsFromPage };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.OlliParsers = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
