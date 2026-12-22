// Service worker: the only part of the extension that talks to the Olli API.
// It syncs LinkedIn analytics, clips pages to the team's Feed from the context
// menu, the Alt+Shift+O shortcut and the popup (spec 14.2), and adds Reddit
// posts the person chooses in the popup.

import './lib/clip.js';
import './lib/reddit.js';

const OLLI_API_BASE = 'https://api.ollisocial.com/v1';
const OLLI_APP_BASE = 'https://app.ollisocial.com';
const { MENU, isWebAddress, readPage, clipBody, resultMessage, showToast } = globalThis.OlliClip;
const Reddit = globalThis.OlliReddit;
const INSIGHTS_TIMEOUT = 12000;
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
    return {
      ok: true, user: data.user, workspace: data.workspace, feed: data.feed || null,
      appUrl: data.app_url || OLLI_APP_BASE,
    };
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
  if (status.ok) await write({ olli_app_url: status.appUrl });
  return { ...status, lastSync: stored.olli_last_sync, error: stored.olli_error, pending: stored.olli_pending?.length || 0 };
}

async function disconnect() {
  await chrome.storage.local.remove(['olli_extension_token', 'olli_last_sync', 'olli_error', 'olli_pending', 'olli_app_url']);
  await setBadge(false);
  return { ok: false, reason: 'missing' };
}

// --- Clipping --------------------------------------------------------------

// { ok: true, item } or { ok: false, reason | status, code, message, details }
async function callOlli(path, body) {
  const { olli_extension_token: token } = await read(['olli_extension_token']);
  if (!token) return { ok: false, reason: 'missing' };
  try {
    const response = await fetch(`${OLLI_API_BASE}/extension/${path}`, {
      method: body ? 'POST' : 'GET',
      headers: { 'X-Olli-Extension-Token': token, ...(body && { 'Content-Type': 'application/json' }) },
      ...(body && { body: JSON.stringify(body) }),
    });
    const json = await response.json().catch(() => ({}));
    if (response.ok) return { ok: true, item: json.data };
    if (response.status === 401) return { ok: false, reason: 'invalid' };
    const error = json.error || {};
    return { ok: false, status: response.status, code: error.code, message: error.message, details: error.details };
  } catch (_) {
    return { ok: false, reason: 'offline' };
  }
}

const postClip = async (body) => (isWebAddress(body.url) ? callOlli('clips', body) : { ok: false, reason: 'unclippable' });

// What the page says about itself. Null where Chrome lets no extension in
// (the Web Store, chrome:// pages, the PDF viewer); the tab's address and
// title are used then.
async function readTab(tabId) {
  try {
    const [frame] = await chrome.scripting.executeScript({ target: { tabId }, func: readPage });
    return frame?.result || null;
  } catch (_) {
    return null;
  }
}

async function appUrl() {
  const { olli_app_url: stored } = await read(['olli_app_url']);
  return stored || OLLI_APP_BASE;
}

// A clip from the menu or the shortcut, confirmed in the page or, where the
// page cannot be written to, on the toolbar button.
async function clipAndConfirm(entry, tab, info = {}) {
  if (!tab?.id) return { ok: false, reason: 'unclippable' };
  const page = await readTab(tab.id);
  const result = await postClip(clipBody({ entry, page, tab, info }));
  const message = resultMessage(result, await appUrl());
  try {
    await chrome.scripting.executeScript({ target: { tabId: tab.id }, func: showToast, args: [message] });
  } catch (_) {
    await flashBadge(result.ok || result.status === 409);
  }
  return result;
}

async function flashBadge(ok) {
  await chrome.action.setBadgeText({ text: ok ? '✓' : '!' });
  await chrome.action.setBadgeBackgroundColor({ color: ok ? '#047857' : '#c2410c' });
  setTimeout(async () => {
    const { olli_error: error } = await read(['olli_error']);
    await setBadge(Boolean(error));
  }, 4000);
}

async function handleMenuClick(info, tab) {
  const entry = MENU.find((item) => item.id === info.menuItemId);
  if (entry) return clipAndConfirm(entry.entry, tab, info);
  return null;
}

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    MENU.forEach(({ id, title, contexts }) => chrome.contextMenus.create({ id, title, contexts }));
  });
});

chrome.contextMenus.onClicked.addListener(handleMenuClick);

chrome.commands.onCommand.addListener(async (command, tab) => {
  if (command !== 'clip-page') return;
  const target = tab || (await chrome.tabs.query({ active: true, lastFocusedWindow: true }))[0];
  await clipAndConfirm('shortcut', target);
});

// The popup's Clip view: read the active tab, then clip it with a note.
async function activePage() {
  const [tab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  if (!tab) return { ok: false, reason: 'unclippable' };
  const page = await readTab(tab.id);
  const url = page?.url || tab.url || '';
  return {
    ok: isWebAddress(url),
    reason: isWebAddress(url) ? null : 'unclippable',
    tab: { id: tab.id, url, title: tab.title || '' },
    page,
  };
}

async function clipFromPopup(message) {
  const result = await postClip(clipBody({
    entry: 'popup', page: message.page, tab: message.tab || {}, note: message.note, quote: message.quote,
  }));
  return { ...result, message: resultMessage(result, await appUrl()) };
}

// --- Reddit posts -----------------------------------------------------------
// Read only when the popup is open on a post: activeTab lets the extension in
// for that tab alone, so Reddit needs no standing permission.

async function runInTab(tabId, func, args) {
  try {
    const [frame] = await chrome.scripting.executeScript({ target: { tabId }, func, args });
    return frame?.result ?? null;
  } catch (_) {
    return null;
  }
}

const readRedditPost = async ({ tabId, id }) => ({ ok: true, post: await runInTab(tabId, Reddit.readPost, [id]) });

async function readRedditInsights({ tabId, id }) {
  const metrics = Reddit.parseInsights(await runInTab(tabId, Reddit.readInsights, [id, INSIGHTS_TIMEOUT]));
  return { ok: metrics.views !== undefined, metrics };
}

// Where Reddit's insights cannot be read from the post's page, the person can
// have the tab go to them.
async function openRedditInsights({ tabId, id }) {
  await chrome.tabs.update(tabId, { url: Reddit.insightsUrl(id) });
  const until = Date.now() + INSIGHTS_TIMEOUT;
  while (Date.now() < until) {
    await new Promise((resolve) => { setTimeout(resolve, 300); });
    const path = await runInTab(tabId, () => location.pathname, []);
    if (path?.startsWith(`/poststats/${id}`)) return readRedditInsights({ tabId, id });
  }
  return { ok: false, metrics: {} };
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (sender.id !== chrome.runtime.id) return false;

  const handlers = {
    OLLI_ANALYTICS_DATA: () => enqueue(message.snapshots || []).then(() => ({ ok: true })),
    OLLI_CONNECT: () => connect(String(message.token || '').trim()),
    OLLI_CHECK_STATUS: currentStatus,
    OLLI_DISCONNECT: disconnect,
    OLLI_ACTIVE_PAGE: activePage,
    OLLI_CLIP: () => clipFromPopup(message),
    OLLI_REDDIT_POST: () => readRedditPost(message),
    OLLI_REDDIT_INSIGHTS: () => readRedditInsights(message),
    OLLI_REDDIT_OPEN_INSIGHTS: () => openRedditInsights(message),
    OLLI_REDDIT_OPTIONS: () => callOlli(`reddit_posts?url=${encodeURIComponent(message.url)}`),
    OLLI_REDDIT_ADD: () => callOlli('reddit_posts', message.body),
  };
  const handler = handlers[message.type];
  if (!handler) return false;

  handler().then(sendResponse, () => sendResponse({ ok: false, reason: 'offline' }));
  return true; // The response is sent asynchronously.
});
