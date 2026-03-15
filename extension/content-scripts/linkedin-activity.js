// Runs on linkedin.com/in/*/recent-activity/* pages
// Captures post-level impression data via Voyager API interception (primary)
// and DOM scraping (secondary fallback)

(function() {
  'use strict';

  const capturedUrns = new Set();

  function sendSnapshots(snapshots) {
    if (snapshots.length > 0) {
      chrome.runtime.sendMessage({ type: 'OLLI_ANALYTICS_DATA', snapshots });
    }
  }

  // ---------------------------------------------------------------------------
  // PRIMARY: Intercept LinkedIn Voyager API fetch responses for impression data
  // ---------------------------------------------------------------------------
  const originalFetch = window.fetch;
  window.fetch = async function(...args) {
    const response = await originalFetch.apply(this, args);

    try {
      const url = typeof args[0] === 'string' ? args[0] : (args[0]?.url || '');

      const isAnalyticsEndpoint =
        url.includes('voyagerAnalyticsDashUpdateEngagementStatsV2') ||
        url.includes('voyagerDashOrganizationalEntityAnalytics') ||
        url.includes('voyagerFeedDashMemberUpdates') ||
        url.includes('memberUpdates') ||
        url.includes('updateLikeDistributions') ||
        url.includes('memberNetworkInfo') ||
        url.includes('dashMemberAnalytics') ||
        url.includes('feedDashActivityAnalytics');

      if (isAnalyticsEndpoint) {
        const clone = response.clone();
        clone.json().then((data) => {
          const snapshots = extractImpressionsFromVoyager(data);
          sendSnapshots(snapshots);
        }).catch(() => {});
      }
    } catch (_) {
      // Silently ignore interception errors
    }

    return response;
  };

  // Also intercept XMLHttpRequest for older LinkedIn code paths
  const originalXhrOpen = XMLHttpRequest.prototype.open;
  const originalXhrSend = XMLHttpRequest.prototype.send;

  XMLHttpRequest.prototype.open = function(method, url, ...rest) {
    this._olliUrl = url;
    return originalXhrOpen.call(this, method, url, ...rest);
  };

  XMLHttpRequest.prototype.send = function(...args) {
    this.addEventListener('load', function() {
      try {
        const url = this._olliUrl || '';
        const isAnalyticsEndpoint =
          url.includes('voyagerAnalyticsDashUpdateEngagementStatsV2') ||
          url.includes('voyagerDashOrganizationalEntityAnalytics') ||
          url.includes('voyagerFeedDashMemberUpdates') ||
          url.includes('memberUpdates') ||
          url.includes('updateLikeDistributions') ||
          url.includes('memberNetworkInfo') ||
          url.includes('dashMemberAnalytics') ||
          url.includes('feedDashActivityAnalytics');

        if (isAnalyticsEndpoint && this.responseText) {
          const data = JSON.parse(this.responseText);
          const snapshots = extractImpressionsFromVoyager(data);
          sendSnapshots(snapshots);
        }
      } catch (_) {
        // Silently ignore
      }
    });
    return originalXhrSend.apply(this, args);
  };

  /**
   * Walk a Voyager API response and extract any impression counts keyed by post URN.
   * LinkedIn's internal responses nest data in various shapes; we recursively search
   * for objects containing `impressionCount` (or `numImpressions`) alongside an
   * activity URN identifier.
   */
  function extractImpressionsFromVoyager(data) {
    const snapshots = [];
    const now = new Date().toISOString();

    function walk(obj) {
      if (!obj || typeof obj !== 'object') return;

      if (Array.isArray(obj)) {
        obj.forEach(walk);
        return;
      }

      // Look for impression count fields
      const impressionCount =
        obj.impressionCount ??
        obj.numImpressions ??
        obj.totalImpressions ??
        obj.impression_count ??
        null;

      if (impressionCount != null && Number(impressionCount) > 0) {
        // Try to find the associated post URN
        const urn =
          obj.activityUrn ||
          obj.entityUrn ||
          obj.updateUrn ||
          obj.shareUrn ||
          obj['*activity'] ||
          obj.urn ||
          findUrnInParent(obj);

        if (urn && urn.includes('activity') && !capturedUrns.has(urn)) {
          capturedUrns.add(urn);
          snapshots.push({
            type: 'post_impressions',
            data: {
              linkedin_post_urn: urn,
              impression_count: Number(impressionCount)
            },
            page_url: window.location.href,
            collected_at: now,
          });
        }
      }

      // Recurse into nested objects and arrays
      Object.values(obj).forEach(walk);
    }

    function findUrnInParent(obj) {
      // Some responses put the URN in a sibling or wrapper; scan string values
      for (const val of Object.values(obj)) {
        if (typeof val === 'string' && val.includes('urn:li:activity:')) {
          return val;
        }
      }
      return null;
    }

    walk(data);
    return snapshots;
  }

  // ---------------------------------------------------------------------------
  // SECONDARY FALLBACK: DOM scraping (original approach, kept as backup)
  // ---------------------------------------------------------------------------
  function extractPostMetricsFromDOM() {
    const snapshots = [];
    const postCards = document.querySelectorAll('[data-urn]');

    postCards.forEach((card) => {
      const urn = card.getAttribute('data-urn');
      if (!urn || !urn.includes('activity')) return;
      if (capturedUrns.has(urn)) return; // Already captured via API interception

      const impressionEl = card.querySelector('[class*="impression"]') ||
                           card.querySelector('[aria-label*="impression"]') ||
                           card.querySelector('[class*="analytics"]') ||
                           card.querySelector('[aria-label*="view"]');
      if (!impressionEl) return;

      const impressionText = impressionEl.textContent || impressionEl.getAttribute('aria-label');
      const count = parseInt(impressionText?.replace(/[^0-9]/g, '') || '0', 10);

      if (count > 0) {
        capturedUrns.add(urn);
        snapshots.push({
          type: 'post_impressions',
          data: { linkedin_post_urn: urn, impression_count: count },
          page_url: window.location.href,
          collected_at: new Date().toISOString(),
        });
      }
    });

    sendSnapshots(snapshots);
  }

  // Wait for feed items to load, then run DOM fallback
  setTimeout(extractPostMetricsFromDOM, 4000);

  // Re-run DOM fallback when user scrolls (lazy loading)
  let scrollTimer;
  window.addEventListener('scroll', () => {
    clearTimeout(scrollTimer);
    scrollTimer = setTimeout(extractPostMetricsFromDOM, 2000);
  });
})();
