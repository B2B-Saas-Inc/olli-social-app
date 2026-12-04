// Service worker: the only part of the extension that talks to the Olli API.

const OLLI_API_BASE = 'https://api.ollisocial.com/v1';
const BATCH = 200;
const MAX_PENDING = 600;

const read = (keys) => chrome.storage.local.get(keys);
const write = (values) => chrome.storage.local.set(values);

async function setBadge(problem) {
  await chrome.action.setBadgeText({ text: problem ? '!' : '' });
  if (problem) await chrome.action.setBadgeBackgroundColor({ color: '#c2410c' });
}

// { ok: true, user, workspace, lastSync } or { ok: false, reason: 'missing' | 'invalid' | 'offline' }
async function checkStatus(token) {
  if (!token) return { ok: false, reason: 'missing' };
  try {
    const response = await fetch(`${OLLI_API_BASE}/extension/status`, {
      headers: { 'X-Olli-Extension-Token': token },
    });
    if (response.status === 401) return { ok: false, reason: 'invalid' };
    if (!response.ok) return { ok: false, reason: 'offline' };
    const { data } = await response.json();
    return { ok: true, user: data.user, workspace: data.workspace };
  } catch (_) {
    return { ok: false, reason: 'offline' };
  }
}

async function post(token, snapshots) {
  const response = await fetch(`${OLLI_API_BASE}/extension/analytics`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Olli-Extension-Token': token },
    body: JSON.stringify({ snapshots }),
  });
  if (response.ok) return { ok: true };
  const body = await response.json().catch(() => ({}));
  return { ok: false, status: response.status, message: body.error?.message };
}

// Unsent snapshots are kept and retried with the next batch.
async function sync(incoming) {
  const { olli_extension_token: token, olli_pending: pending = [] } = await read(['olli_extension_token', 'olli_pending']);
  if (!token) return;

  let queue = [...pending, ...incoming].slice(-MAX_PENDING);
  try {
    while (queue.length) {
      const batch = queue.slice(0, BATCH);
      const result = await post(token, batch);
      if (result.status === 401) {
        await write({ olli_pending: queue, olli_error: 'Olli rejected this token. Generate a new one in Olli Settings.' });
        await setBadge(true);
        return;
      }
      if (result.status === 422) {
        // These will never be accepted; keeping them would block everything behind them.
        console.error('[Olli] Dropped a rejected batch:', result.message);
      } else if (!result.ok) {
        throw new Error(result.message || `HTTP ${result.status}`);
      } else {
        await write({ olli_last_sync: new Date().toISOString() });
      }
      queue = queue.slice(batch.length);
    }
    await write({ olli_pending: [], olli_error: null });
    await setBadge(false);
  } catch (error) {
    await write({ olli_pending: queue, olli_error: `Last sync failed: ${error.message}` });
    await setBadge(true);
  }
}

// One sync at a time, so two tabs cannot overwrite each other's queue.
let chain = Promise.resolve();
const enqueue = (snapshots) => (chain = chain.then(() => sync(snapshots)).catch((e) => console.error('[Olli]', e)));

async function connect(token) {
  const status = await checkStatus(token);
  if (status.ok) {
    await write({ olli_extension_token: token, olli_error: null });
    await setBadge(false);
    enqueue([]);
  }
  return status;
}

async function currentStatus() {
  const stored = await read(['olli_extension_token', 'olli_last_sync', 'olli_error', 'olli_pending']);
  const status = await checkStatus(stored.olli_extension_token);
  return { ...status, lastSync: stored.olli_last_sync, error: stored.olli_error, pending: stored.olli_pending?.length || 0 };
}

async function disconnect() {
  await chrome.storage.local.remove(['olli_extension_token', 'olli_last_sync', 'olli_error', 'olli_pending']);
  await setBadge(false);
  return { ok: false, reason: 'missing' };
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (sender.id !== chrome.runtime.id) return false;

  const handlers = {
    OLLI_ANALYTICS_DATA: () => enqueue(message.snapshots || []).then(() => ({ ok: true })),
    OLLI_CONNECT: () => connect(String(message.token || '').trim()),
    OLLI_CHECK_STATUS: currentStatus,
    OLLI_DISCONNECT: disconnect,
  };
  const handler = handlers[message.type];
  if (!handler) return false;

  handler().then(sendResponse, () => sendResponse({ ok: false, reason: 'offline' }));
  return true; // The response is sent asynchronously.
});
