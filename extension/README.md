# Olli Social Chrome Extension

Sends analytics that the LinkedIn API does not give Olli, read from the pages a
member opens on linkedin.com:

- Personal SSI score when displayed on the member's LinkedIn SSI page
- Post impressions (their own posts)
- Profile views and search appearances
- Follower and connection counts

Social Selling Index and audience demographics are not collected.

## Setup

1. Install the extension (or load this folder unpacked, below).
2. In Olli, open **Settings → Integrations → Chrome Extension** and generate a token.
3. Click the extension icon, paste the token, and click **Connect**.
4. On LinkedIn, open your analytics dashboard, your connections page, or your recent posts.

An orange `!` on the icon means the last sync failed; open the popup for the reason.

## Development

1. Open `chrome://extensions` and turn on **Developer mode**.
2. Click **Load unpacked** and choose this `extension/` directory.
3. After editing, press reload on the extension card, then reload open LinkedIn tabs.

```bash
node --test extension/test/*.test.js
```

## How it works

- Version 1.1.1 reads visible counters only. It no longer intercepts network
  responses, so an impression count not displayed by LinkedIn is not collected.
- `content-scripts/collector.js` stays loaded across LinkedIn's in-app navigation
  and reads impression lines and dashboard tiles.
- `lib/parsers.js` holds the extraction rules. Page-text rules assume LinkedIn is
  set to English, and need updating when LinkedIn changes its wording.
- `background.js` stores the token, sends batches, and retries failed ones.

## Data collection

Data is read only from LinkedIn pages you have open, and is sent to your Olli
workspace. Nothing is collected in the background. LinkedIn's User Agreement
restricts browser extensions that read its pages; check that this is acceptable
for your team before distributing the extension.

## Owner release

From the Rails repo root run `sh extension/package.sh`. The resulting ZIP has
manifest.json at its root and contains only the runtime files. Extract it into
an empty folder to smoke-test with Load unpacked. In the Chrome Web Store
Developer Dashboard check your existing item's ID, visibility, status and
highest uploaded version before uploading (the manifest version must be higher). Update that
item to preserve installs; don't create a duplicate just because the install
button is missing. Review the privacy disclosure, host permissions and
LinkedIn terms before submission. Once the listing is accessible to your users,
set VITE_CHROME_EXTENSION_URL to its verified public or unlisted URL and rebuild
the frontend. No listing URL or publisher credentials belong in the ZIP.
