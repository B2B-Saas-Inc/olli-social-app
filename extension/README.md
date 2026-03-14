# Olli Social Chrome Extension

Connects your LinkedIn analytics to the Olli Social platform. When installed and configured,
the extension passively collects analytics data as you browse LinkedIn and syncs it to your
Olli workspace -- unlocking metrics unavailable via the LinkedIn API alone:

- **Profile views** (last 90 days)
- **Search appearances** (weekly)
- **Post impressions** (per-post, from LinkedIn analytics dashboard)
- **Audience demographics** (via Voyager API interception)
- **SSI score** (Social Selling Index)
- **Follower growth** history

## Setup

1. Install from Chrome Web Store (or load unpacked for development)
2. Click the extension icon in your browser toolbar
3. Go to **Olli Settings -> Integrations** and copy your Extension Token
4. Paste the token into the extension popup and click **Connect**
5. Browse LinkedIn normally -- analytics sync automatically

## Development

Load as unpacked extension:
1. Open `chrome://extensions`
2. Enable **Developer mode**
3. Click **Load unpacked** -> select this `extension/` directory

## Data Collection

The extension only collects data when you actively browse relevant LinkedIn pages.
It does **not** scrape in the background or access any LinkedIn data without user interaction.
All data is sent to your Olli workspace and never shared with third parties.
