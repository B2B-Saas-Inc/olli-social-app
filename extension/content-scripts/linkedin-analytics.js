// Runs on linkedin.com/analytics/* pages
// Extracts profile views, search appearances, and SSI data

(function() {
  'use strict';

  // Wait for LinkedIn\'s React app to render analytics data
  function waitForElement(selector, timeout = 10000) {
    return new Promise((resolve, reject) => {
      const el = document.querySelector(selector);
      if (el) return resolve(el);

      const observer = new MutationObserver(() => {
        const el = document.querySelector(selector);
        if (el) {
          observer.disconnect();
          resolve(el);
        }
      });

      observer.observe(document.body, { childList: true, subtree: true });
      setTimeout(() => { observer.disconnect(); reject(new Error('Timeout')); }, timeout);
    });
  }

  function extractNumber(text) {
    if (!text) return 0;
    const cleaned = text.replace(/,/g, '').replace(/[^0-9]/g, '');
    return parseInt(cleaned, 10) || 0;
  }

  async function collectAnalytics() {
    const snapshots = [];
    const pageUrl = window.location.href;
    const collectedAt = new Date().toISOString();

    try {
      // Profile views -- typically shown as a large number on the profile analytics page
      const profileViewsEl = await waitForElement('[data-test-analytics-profile-views]', 5000).catch(() => null);
      if (profileViewsEl) {
        snapshots.push({
          type: 'profile_views',
          data: { count: extractNumber(profileViewsEl.textContent), period: 'last_90_days' },
          page_url: pageUrl,
          collected_at: collectedAt,
        });
      }

      // Search appearances
      const searchEl = await waitForElement('[data-test-analytics-search-appearances]', 3000).catch(() => null);
      if (searchEl) {
        snapshots.push({
          type: 'search_appearances',
          data: { count: extractNumber(searchEl.textContent), period: 'last_week' },
          page_url: pageUrl,
          collected_at: collectedAt,
        });
      }

      // Follower count delta shown on analytics pages
      const followerEl = document.querySelector('[data-test-analytics-followers-count]');
      if (followerEl) {
        snapshots.push({
          type: 'follower_growth',
          data: { count: extractNumber(followerEl.textContent) },
          page_url: pageUrl,
          collected_at: collectedAt,
        });
      }

    } catch (err) {
      console.warn('[Olli] Analytics extraction error:', err);
    }

    // Also intercept Voyager API responses (more reliable than DOM)
    // This is set up separately via XHR interception below

    if (snapshots.length > 0) {
      chrome.runtime.sendMessage({
        type: 'OLLI_ANALYTICS_DATA',
        snapshots,
      });
    }
  }

  // Intercept LinkedIn\'s internal XHR/fetch calls to capture Voyager API data
  const originalFetch = window.fetch;
  window.fetch = async function(...args) {
    const response = await originalFetch.apply(this, args);
    const url = typeof args[0] === 'string' ? args[0] : args[0].url;

    if (url && url.includes('voyagerDashProfileComponents') && url.includes('analyticsAggregatedEntityProfileCard')) {
      const clone = response.clone();
      clone.json().then((data) => {
        const elements = data?.elements || [];
        const analyticsCards = elements.filter(e => e.components?.analyticsCard);
        if (analyticsCards.length > 0) {
          chrome.runtime.sendMessage({
            type: 'OLLI_ANALYTICS_DATA',
            snapshots: [{
              type: 'profile_views',
              data: { voyager_raw: analyticsCards, extracted_at: new Date().toISOString() },
              page_url: window.location.href,
              collected_at: new Date().toISOString(),
            }],
          });
        }
      }).catch(() => {});
    }

    return response;
  };

  // Run after a short delay to let LinkedIn\'s app initialize
  setTimeout(collectAnalytics, 3000);
})();
