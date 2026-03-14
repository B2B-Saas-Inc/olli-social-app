// Service worker: handles all API calls to Olli backend
// Receives messages from content scripts and forwards to backend

const OLLI_API_BASE = 'https://api.olli.social/api/v1';

async function getToken() {
  return new Promise((resolve) => {
    chrome.storage.local.get(['olli_extension_token'], (result) => {
      resolve(result.olli_extension_token || null);
    });
  });
}

async function sendToOlli(snapshots) {
  const token = await getToken();
  if (!token) {
    console.warn('[Olli] No extension token configured. Visit extension popup to set up.');
    return;
  }

  try {
    const response = await fetch(`${OLLI_API_BASE}/extension/analytics`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Olli-Extension-Token': token,
      },
      body: JSON.stringify({ snapshots }),
    });

    if (!response.ok) {
      const error = await response.json();
      console.error('[Olli] API error:', error);
    } else {
      const result = await response.json();
      console.log(`[Olli] Synced ${result.data?.received} snapshots`);
    }
  } catch (err) {
    console.error('[Olli] Network error:', err);
  }
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.type === 'OLLI_ANALYTICS_DATA') {
    sendToOlli(message.snapshots).then(() => sendResponse({ ok: true }));
    return true; // Keep channel open for async response
  }

  if (message.type === 'OLLI_CHECK_STATUS') {
    getToken().then((token) => {
      if (!token) return sendResponse({ connected: false });

      fetch(`${OLLI_API_BASE}/extension/status`, {
        headers: { 'X-Olli-Extension-Token': token },
      })
        .then((r) => r.json())
        .then((data) => sendResponse({ connected: true, user: data.data?.user, workspace: data.data?.workspace }))
        .catch(() => sendResponse({ connected: false }));
    });
    return true;
  }
});
