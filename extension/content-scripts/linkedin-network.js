// Runs on linkedin.com/mynetwork/network-manager/* pages
// Captures connection count and follower data

(function() {
  'use strict';

  function extractNetworkData() {
    const snapshots = [];
    const pageUrl = window.location.href;

    // Connection count
    const connectionEls = document.querySelectorAll('[aria-label*="connection"], [class*="connection-count"]');
    connectionEls.forEach((el) => {
      const count = parseInt(el.textContent?.replace(/[^0-9]/g, '') || '0', 10);
      if (count > 0) {
        snapshots.push({
          type: 'follower_growth',
          data: { connection_count: count },
          page_url: pageUrl,
          collected_at: new Date().toISOString(),
        });
      }
    });

    if (snapshots.length > 0) {
      chrome.runtime.sendMessage({ type: 'OLLI_ANALYTICS_DATA', snapshots });
    }
  }

  setTimeout(extractNetworkData, 3000);
})();
