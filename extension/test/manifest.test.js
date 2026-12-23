// Run with: node --test extension/test/*.test.js
// Phase 5 acceptance (spec 18.1): only activeTab, contextMenus and scripting
// are added to the permissions; no new host permissions.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..');
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'manifest.json'), 'utf8'));

test('adds only activeTab, contextMenus and scripting to the permissions', () => {
  assert.deepEqual([...manifest.permissions].sort(), ['activeTab', 'contextMenus', 'scripting', 'storage']);
  assert.deepEqual(manifest.host_permissions, ['https://www.linkedin.com/*', 'https://api.ollisocial.com/*']);
  assert.equal(manifest.optional_permissions, undefined);
  assert.equal(manifest.optional_host_permissions, undefined);
});

test('is version 1.3.0, named Olli Social, with the clip shortcut', () => {
  assert.equal(manifest.version, '1.3.0');
  assert.equal(manifest.name, 'Olli Social');
  assert.equal(manifest.description, "Clip content to your team's feed, connect your LinkedIn analytics and add your Reddit posts.");
  assert.equal(manifest.commands['clip-page'].suggested_key.default, 'Alt+Shift+O');
});

test('package.sh ships every file the manifest and popup load, and nothing that is not there', () => {
  const script = fs.readFileSync(path.join(root, 'package.sh'), 'utf8');
  const zipped = script.slice(script.indexOf('zip -Xq')).split(/\s+/).filter((part) => /\.(js|json|html|css|png|svg|woff2|txt)$/.test(part));
  zipped.forEach((file) => assert.ok(fs.existsSync(path.join(root, file)), `${file} is missing`));
  const needed = [
    'manifest.json', manifest.background.service_worker, ...manifest.content_scripts.flatMap((script) => script.js),
    manifest.action.default_popup, ...Object.values(manifest.icons), 'lib/clip.js', 'lib/reddit.js',
    'popup/popup.js', 'popup/reddit.js', 'popup/popup.css', 'popup/tokens.css', 'fonts/Inter-Variable.woff2', 'icons/olli-mark.svg',
  ];
  needed.forEach((file) => assert.ok(zipped.includes(file), `package.sh leaves out ${file}`));
  assert.ok(!fs.existsSync(path.join(root, 'content-scripts/page-interceptor.js')), 'the unused interceptor is back');
});

test('the notice before connecting says when each kind of Reddit data is sent', () => {
  const popup = fs.readFileSync(path.join(root, 'popup/index.html'), 'utf8');
  assert.match(popup, /when you open this window on a Reddit post: the post's address/);
  assert.match(popup, /when you add a Reddit post or update its numbers: its address, title, text, picture and date/);
});

test('the popup uses the design system tokens as vendored', () => {
  const vendored = path.join(root, '..', 'vendor', 'olli-social-design', 'tokens', 'dist', 'tokens.css');
  assert.equal(fs.readFileSync(path.join(root, 'popup/tokens.css'), 'utf8'), fs.readFileSync(vendored, 'utf8'));
});
