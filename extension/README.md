# Olli Social Chrome Extension

Version 1.2.0 does two things for a member of an Olli workspace:

- **Clips** pages, passages and images to the team's Feed, from the right-click
  menu, the toolbar button or **Alt+Shift+O**. An admin's clip goes straight
  into the Feed; anyone else's waits for an admin.
- **Syncs LinkedIn analytics** that the LinkedIn API does not give Olli, read
  from the pages a member opens on linkedin.com: post impressions (their own
  posts), profile views, search appearances, follower and connection counts, and
  the personal SSI score when it is displayed. Social Selling Index details and
  audience demographics are not collected.

## Setup

1. Install the extension (or load this folder unpacked, below).
2. In Olli, open **Settings → Integrations → Chrome Extension** and generate a token.
3. Click the extension icon, paste the token, and click **Agree and connect**.
4. Right-click a page, a selection or an image and choose **Clip … to Olli**.
   For analytics, open your LinkedIn analytics, your connections page or your recent posts.

An orange `!` on the icon means the last sync failed; open the popup for the reason.

## Development

1. Open `chrome://extensions` and turn on **Developer mode**.
2. Click **Load unpacked** and choose this `extension/` directory.
3. After editing, press reload on the extension card, then reload open tabs.

```bash
node --test extension/test/*.test.js
```

## How it works

- `background.js` is the only part that talks to Olli. It stores the token,
  sends analytics batches and retries failed ones, adds the three context-menu
  entries and the shortcut, and sends clips to `POST /v1/extension/clips`.
- `lib/clip.js` builds a clip from a menu click, the shortcut or the popup, and
  holds `readPage` and `showToast`, which run in the clipped tab through
  `chrome.scripting.executeScript`. The extension reaches a page only when the
  person clips it (`activeTab`); it has no access to other sites.
- When a clip is made, the extension sends the page's address, title, `og:` and
  `twitter:` tags, the selected text and the chosen picture's address. The
  server reads the page itself and uses those only when it cannot; it fetches
  and stores any picture itself.
- `popup/` opens on the **Clip** view anywhere but LinkedIn, where it opens on
  **LinkedIn analytics**. Its styles use `popup/tokens.css` and `fonts/`,
  copies of the design system the app vendors in
  `vendor/olli-social-design`; `package.sh` refreshes them.
- `content-scripts/collector.js` stays loaded across LinkedIn's in-app
  navigation and reads impression lines and dashboard tiles; it reads visible
  counters only. `lib/parsers.js` holds the extraction rules, which assume
  LinkedIn is set to English.

## Data collection

Analytics are read only from LinkedIn pages you have open; clips are sent only
when you clip. Both go to your Olli workspace. Nothing is collected in the
background. LinkedIn's User Agreement restricts browser extensions that read its
pages; check that this is acceptable for your team before distributing the
extension.

## Owner release

From the Rails repo root run `sh extension/package.sh`. The resulting ZIP has
manifest.json at its root and contains only the runtime files. Extract it into
an empty folder to smoke-test with Load unpacked.

Version 1.2.0 adds the `contextMenus`, `activeTab` and `scripting` permissions,
so the update goes through Chrome Web Store review, and Chrome asks existing
users to accept the new permissions. `store/listing.md` has the new name,
description, permission justifications and data-use answers, and
`store/screenshots/` the new screenshots. Update the privacy policy's
browser-extension section for clipping before you submit.

In the Chrome Web Store Developer Dashboard check your existing item's ID,
visibility, status and highest uploaded version before uploading (the manifest
version must be higher). Update that item to preserve installs; don't create a
duplicate just because the install button is missing. Once the listing is
accessible to your users, set VITE_CHROME_EXTENSION_URL to its verified public
or unlisted URL and rebuild the frontend. No listing URL or publisher
credentials belong in the ZIP.
