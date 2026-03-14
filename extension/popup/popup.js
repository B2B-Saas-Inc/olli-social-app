const statusSection = document.getElementById('status-section');
const setupSection = document.getElementById('setup-section');
const tokenInput = document.getElementById('token-input');
const connectBtn = document.getElementById('connect-btn');

function renderConnected(data) {
  statusSection.innerHTML = `
    <div class="status connected">
      <div class="status-label">Connected</div>
      <div class="user-info">${data.user?.name || 'Unknown'} &middot; ${data.workspace?.name || 'Unknown workspace'}</div>
    </div>
    <div class="sync-info">Analytics will sync automatically as you browse LinkedIn.</div>
    <button class="secondary" id="disconnect-btn">Disconnect</button>
  `;
  setupSection.style.display = 'none';

  document.getElementById('disconnect-btn').addEventListener('click', () => {
    chrome.storage.local.remove(['olli_extension_token'], () => {
      renderDisconnected();
    });
  });
}

function renderDisconnected() {
  statusSection.innerHTML = `
    <div class="status disconnected">
      <div class="status-label">Not Connected</div>
      <div class="user-info">Enter your Olli token to start syncing analytics.</div>
    </div>
  `;
  setupSection.style.display = 'block';
}

function renderError(message) {
  statusSection.innerHTML = `
    <div class="status disconnected">
      <div class="status-label">Connection Failed</div>
      <div class="user-info">${message}</div>
    </div>
  `;
  setupSection.style.display = 'block';
}

// Check current connection status
chrome.runtime.sendMessage({ type: 'OLLI_CHECK_STATUS' }, (response) => {
  if (chrome.runtime.lastError) return renderDisconnected();
  if (response?.connected) {
    renderConnected(response);
  } else {
    renderDisconnected();
  }
});

connectBtn.addEventListener('click', () => {
  const token = tokenInput.value.trim();
  if (!token) return;

  connectBtn.textContent = 'Connecting...';
  connectBtn.disabled = true;

  chrome.storage.local.set({ olli_extension_token: token }, () => {
    chrome.runtime.sendMessage({ type: 'OLLI_CHECK_STATUS' }, (response) => {
      connectBtn.textContent = 'Connect';
      connectBtn.disabled = false;

      if (response?.connected) {
        renderConnected(response);
      } else {
        chrome.storage.local.remove(['olli_extension_token']);
        renderError('Invalid token. Please check your token and try again.');
      }
    });
  });
});
