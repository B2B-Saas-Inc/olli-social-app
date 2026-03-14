// Runs on linkedin.com/in/*/recent-activity/* pages
// Captures post-level impression data visible on post cards

(function() {
  'use strict';

  function extractPostMetrics() {
    const snapshots = [];
    const postCards = document.querySelectorAll('[data-urn]');

    postCards.forEach((card) => {
      const urn = card.getAttribute('data-urn');
      if (!urn || !urn.includes('activity')) return;

      const impressionEl = card.querySelector('[class*="impression"]') ||
                           card.querySelector('[aria-label*="impression"]');
      if (!impressionEl) return;

      const impressionText = impressionEl.textContent || impressionEl.getAttribute('aria-label');
      const count = parseInt(impressionText?.replace(/[^0-9]/g, '') || '0', 10);

      if (count > 0) {
        snapshots.push({
          type: 'post_impressions',
          data: { linkedin_post_urn: urn, impression_count: count },
          page_url: window.location.href,
          collected_at: new Date().toISOString(),
        });
      }
    });

    if (snapshots.length > 0) {
      chrome.runtime.sendMessage({ type: 'OLLI_ANALYTICS_DATA', snapshots });
    }
  }

  // Wait for feed items to load
  setTimeout(extractPostMetrics, 4000);

  // Re-run when user scrolls (lazy loading)
  let scrollTimer;
  window.addEventListener('scroll', () => {
    clearTimeout(scrollTimer);
    scrollTimer = setTimeout(extractPostMetrics, 2000);
  });
})();
