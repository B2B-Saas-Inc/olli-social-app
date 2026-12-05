const statusSection = document.getElementById('status-section');
const setupSection = document.getElementById('setup-section');
const tokenInput = document.getElementById('token-input');
const connectBtn = document.getElementById('connect-btn');

const send = (message) =>
  chrome.runtime.sendMessage(message).catch(() => ({ ok: false, reason: 'offline' }));

// Text only: names come from the server and must never be parsed as HTML.
function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
}

function show(kind, label, detail, extra = []) {
  const box = element('div', `status ${kind}`);
  box.append(element('div', 'status-label', label), element('div', 'user-info', detail));
  statusSection.replaceChildren(box, ...extra);
}

function disconnectButton() {
  const button = element('button', 'secondary', 'Disconnect');
  button.addEventListener('click', async () => render(await send({ type: 'OLLI_DISCONNECT' })));
  return button;
}

function render(status) {
  if (status.ok) {
    const info = status.lastSync
      ? `Last sync ${new Date(status.lastSync).toLocaleString()}.`
      : 'Nothing synced yet. Open your LinkedIn analytics or your recent posts.';
    const extra = [element('div', 'sync-info', info)];
    if (status.error) extra.push(element('div', 'sync-info warning', status.error));
    extra.push(disconnectButton());
    show('connected', 'Connected', `${status.user?.name || status.user?.email || ''} · ${status.workspace?.name || ''}`, extra);
    setupSection.hidden = true;
    return;
  }

  if (status.reason === 'offline') {
    show('disconnected', 'Cannot reach Olli', 'Your token is saved. Check your connection and reopen this window.', [disconnectButton()]);
    setupSection.hidden = true;
    return;
  }

  show(
    'disconnected',
    status.reason === 'invalid' ? 'Token not accepted' : 'Not connected',
    status.reason === 'invalid'
      ? 'It may have been revoked or replaced. Paste a new one from Olli Settings.'
      : 'Enter your Olli token to start syncing analytics.'
  );
  setupSection.hidden = false;
}

async function connect() {
  const token = tokenInput.value.trim();
  if (!token) return;
  connectBtn.textContent = 'Connecting...';
  connectBtn.disabled = true;
  const status = await send({ type: 'OLLI_CONNECT', token });
  connectBtn.textContent = 'Agree and connect';
  connectBtn.disabled = false;
  if (status.ok) render(await send({ type: 'OLLI_CHECK_STATUS' }));
  else if (status.reason === 'offline') show('disconnected', 'Cannot reach Olli', 'Check your connection and try again.');
  else render(status);
}

connectBtn.addEventListener('click', connect);
tokenInput.addEventListener('keydown', (event) => event.key === 'Enter' && connect());

show('disconnected', 'Checking...', '');
send({ type: 'OLLI_CHECK_STATUS' }).then(render);
