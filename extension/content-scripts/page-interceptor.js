// Runs in the page's own JavaScript world (manifest "world": "MAIN"), which is
// the only place LinkedIn's fetch and XHR calls are visible. It has no access to
// extension APIs: matching responses are handed to collector.js by postMessage.

(function () {
  'use strict';

  const MAX_BODY = 5_000_000;

  function isVoyager(url) {
    return typeof url === 'string' && url.includes('/voyager/api/');
  }

  function forward(url, body) {
    if (typeof body !== 'string' || body.length > MAX_BODY || !/impression/i.test(body)) return;
    window.postMessage({ source: 'olli-page', url, body }, window.location.origin);
  }

  const originalFetch = window.fetch;
  window.fetch = function (...args) {
    const request = originalFetch.apply(this, args);
    try {
      const url = typeof args[0] === 'string' ? args[0] : args[0]?.url ?? String(args[0]);
      if (isVoyager(url)) {
        request
          .then((response) => response.clone().text())
          .then((body) => forward(url, body))
          .catch(() => {});
      }
    } catch (_) {
      // Never disturb the page.
    }
    return request;
  };

  const originalOpen = XMLHttpRequest.prototype.open;
  const originalSend = XMLHttpRequest.prototype.send;

  XMLHttpRequest.prototype.open = function (method, url, ...rest) {
    this.__olliUrl = String(url);
    return originalOpen.call(this, method, url, ...rest);
  };

  XMLHttpRequest.prototype.send = function (...args) {
    if (isVoyager(this.__olliUrl)) {
      this.addEventListener('load', () => {
        try {
          const url = this.__olliUrl;
          if (this.responseType === '' || this.responseType === 'text') forward(url, this.responseText);
          else if (this.responseType === 'json') forward(url, JSON.stringify(this.response));
          else if (this.responseType === 'blob') this.response.text().then((body) => forward(url, body));
        } catch (_) {
          // Never disturb the page.
        }
      });
    }
    return originalSend.apply(this, args);
  };
})();
