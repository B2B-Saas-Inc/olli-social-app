# Olli Social Chrome Extension

Sends analytics that the LinkedIn API does not give Olli, read from the pages a
member opens on linkedin.com:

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

- `content-scripts/page-interceptor.js` runs in the page's own JavaScript world,
  the only place LinkedIn's network responses are visible, and forwards matching
  ones to the collector.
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
