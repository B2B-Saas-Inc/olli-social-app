// The toolbar popup (spec 14.2): a Clip view, opened first anywhere but
// LinkedIn, and the LinkedIn analytics connection as a second view. Every
// call to Olli goes through background.js.

const $ = (id) => document.getElementById(id);
const send = (message) => chrome.runtime.sendMessage(message).catch(() => ({ ok: false, reason: 'offline' }));

const NOTE_LIMIT = 140;
const state = { status: null, active: null, quote: undefined };

// Text only: names and titles come from servers and pages, never parsed as HTML.
function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
}

function announce(text) {
  $('live').textContent = '';
  setTimeout(() => { $('live').textContent = text; }, 50);
}

// --- Tabs: arrow keys move between them (16) -----------------------------

const tabs = [$('tab-clip'), $('tab-analytics')];

function selectTab(tab, focus = false) {
  tabs.forEach((each) => {
    const selected = each === tab;
    each.setAttribute('aria-selected', String(selected));
    each.tabIndex = selected ? 0 : -1;
    $(each.getAttribute('aria-controls')).hidden = !selected;
  });
  $('heading').textContent = tab === tabs[0] ? 'Clip to Olli' : 'LinkedIn analytics';
  if (focus) tab.focus();
}

tabs.forEach((tab, index) => {
  tab.addEventListener('click', () => selectTab(tab));
  tab.addEventListener('keydown', (event) => {
    const step = { ArrowRight: 1, ArrowLeft: -1 }[event.key];
    if (event.key === 'Home') selectTab(tabs[0], true);
    else if (event.key === 'End') selectTab(tabs[tabs.length - 1], true);
    else if (step) selectTab(tabs[(index + step + tabs.length) % tabs.length], true);
    else return;
    event.preventDefault();
  });
});

// --- Connection -----------------------------------------------------------

function showConnect(reason) {
  $('views').hidden = true;
  $('offline').hidden = true;
  $('connect').hidden = false;
  $('heading').textContent = 'Olli Social';
  $('workspace-name').textContent = '';
  $('connect-reason').textContent = reason === 'invalid'
    ? 'Your token was not accepted. It may have expired or been replaced. Paste a new one.'
    : 'Paste the token from your Olli settings to clip pages and sync your LinkedIn analytics.';
}

function showOffline() {
  $('views').hidden = true;
  $('connect').hidden = true;
  $('offline').hidden = false;
}

function renderAnalytics(status) {
  const box = element('div', 'panel positive');
  box.append(element('p', 'panel-title', 'Connected'));
  box.append(element('p', 'detail', [status.user?.name || status.user?.email, status.workspace?.name].filter(Boolean).join(' · ')));
  box.append(element('p', 'sync', status.lastSync
    ? `Last sync ${new Date(status.lastSync).toLocaleString()}.`
    : 'Nothing synced yet. Open your LinkedIn analytics or your recent posts.'));
  if (status.error) box.append(element('p', 'sync', status.error));
  $('analytics-status').replaceChildren(box);
}

async function connect() {
  const token = $('token-input').value.trim();
  if (!token) return;
  $('connect-btn').textContent = 'Connecting…';
  $('connect-btn').disabled = true;
  const result = await send({ type: 'OLLI_CONNECT', token });
  $('connect-btn').textContent = 'Agree and connect';
  $('connect-btn').disabled = false;
  if (result.ok) {
    $('token-input').value = '';
    announce('Connected.');
    start();
  } else if (result.reason === 'offline') {
    $('connect-reason').textContent = 'Olli could not be reached. Check your connection and try again.';
  } else {
    showConnect('invalid');
  }
}

async function disconnect() {
  await send({ type: 'OLLI_DISCONNECT' });
  showConnect('missing');
  announce('Disconnected.');
}

$('connect-btn').addEventListener('click', connect);
$('token-input').addEventListener('keydown', (event) => event.key === 'Enter' && connect());
$('disconnect-btn').addEventListener('click', disconnect);
$('offline-disconnect-btn').addEventListener('click', disconnect);

// --- Clip view ------------------------------------------------------------

function clipState(text) {
  $('clip-state').textContent = text;
  $('clip-state').hidden = !text;
  $('clip-form').hidden = Boolean(text);
}

function showResult(message) {
  const box = $('clip-result');
  box.className = `panel ${message.tone}`;
  box.hidden = false;
  $('clip-result-text').textContent = message.text;
  const link = $('clip-result-link');
  link.hidden = !message.link;
  if (message.link) {
    link.href = message.link;
    link.textContent = message.linkText || 'Open in Olli';
  }
  announce(message.text);
}

function renderQuote() {
  const quote = state.quote === undefined ? state.active?.page?.selection : state.quote;
  $('quote-box').hidden = !quote;
  $('quote').textContent = quote || '';
}

function renderClip(status, active) {
  const feed = status.feed || {};
  if (!feed.enabled) return clipState(`The Feed is not turned on for ${status.workspace?.name || 'your workspace'}. An admin can turn it on in Olli.`);
  if (!feed.can_clip) return clipState('Only workspace members can clip to the Feed.');
  if (!active.ok) return clipState('This page cannot be clipped. Open a web page whose address starts with http or https.');

  clipState('');
  const page = active.page || {};
  const url = active.tab.url;
  let host = '';
  try { host = new URL(url).hostname.replace(/^www\./, ''); } catch (_) { /* shown without a site */ }
  $('preview-site').textContent = page.site_name || host;
  $('preview-title').textContent = page.title || active.tab.title || url;
  if (page.image_url) {
    $('preview-image').src = new URL(page.image_url, url).href;
    $('preview-image').alt = `Preview image from ${page.site_name || host}`;
    $('preview-image').addEventListener('error', () => { $('preview-picture').hidden = true; }, { once: true });
    $('preview-picture').hidden = false;
  }
  renderQuote();
  $('destination').textContent = feed.clips_approved_at_once
    ? 'Added straight away, because you are an admin.'
    : 'Sent to an admin for approval first.';
}

$('quote-remove').addEventListener('click', () => {
  state.quote = null;
  renderQuote();
  announce('The selected text will be left out.');
  $('note').focus();
});

$('note').addEventListener('input', () => {
  const left = NOTE_LIMIT - $('note').value.length;
  $('note-count').textContent = `${left} character${left === 1 ? '' : 's'} left`;
});

$('clip-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const button = $('clip-btn');
  button.disabled = true;
  button.textContent = 'Clipping…';
  const result = await send({
    type: 'OLLI_CLIP',
    page: state.active.page,
    tab: state.active.tab,
    note: $('note').value,
    quote: state.quote === undefined ? undefined : state.quote,
  });
  showResult(result.message || { tone: 'negative', text: 'That clip did not work. Try again.' });
  if (result.ok || result.status === 409) {
    button.textContent = result.ok ? 'Clipped' : 'Clip to feed';
    $('clip-form').querySelectorAll('textarea, button').forEach((control) => { control.disabled = true; });
  } else {
    if (result.reason === 'invalid' || result.reason === 'missing') return showConnect(result.reason);
    button.disabled = false;
    button.textContent = 'Clip to feed';
  }
});

// --- Start ----------------------------------------------------------------

async function start() {
  const [status, active] = await Promise.all([send({ type: 'OLLI_CHECK_STATUS' }), send({ type: 'OLLI_ACTIVE_PAGE' })]);
  state.status = status;
  state.active = active;
  if (!status.ok) return status.reason === 'offline' ? showOffline() : showConnect(status.reason);

  $('connect').hidden = true;
  $('offline').hidden = true;
  $('views').hidden = false;
  $('workspace-name').textContent = status.workspace?.name || '';
  if (status.appUrl) $('settings-link').href = `${status.appUrl}/settings?tab=integrations`;
  renderAnalytics(status);
  renderClip(status, active);

  const onLinkedIn = /^https:\/\/([a-z0-9-]+\.)*linkedin\.com\//i.test(active.tab?.url || '');
  selectTab(onLinkedIn ? tabs[1] : tabs[0]);
}

start();
