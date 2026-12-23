# Chrome Web Store listing, version 1.3.0

Prepared for the owner. Nothing here has been submitted. Update the existing
item (`mfdjpgmdffnbnmdpkahdfeihkebflbck`); don't create a new one.

## Before you submit

1. Update the privacy policy's browser-extension section
   (`ollisocial.com/privacy#browser-extension`, in `src/app/privacy/page.tsx`
   of olli-social-marketing) to cover clips and Reddit posts, and check that it is live.
2. Build the ZIP with `sh extension/package.sh` and upload it as the new version.
3. Replace the listing's text and images with the ones below.
4. Fill in the Privacy practices tab from the answers below.
5. Fill in the test instructions, with a working token for a test workspace.

## Store listing tab

**Name** (from the manifest): Olli Social

**Summary** (from the manifest, 132 characters at most):
Clip content to your team's feed, connect your LinkedIn analytics and add your Reddit posts.

**Category:** Productivity → Workflow & Planning

**Language:** English

**Description:**

> Olli Social helps a company's people share its story on social media. The
> extension brings three things into Chrome for members of an Olli workspace.
>
> Clip to your team's feed
> - Right-click a page, a passage you selected or an image and choose "Clip
>   to Olli", or press Alt+Shift+O.
> - Or open the toolbar button to see the preview, keep or leave out the
>   selected passage, and add a note on why the team should share it.
> - An admin's clips go straight into the feed. Anyone else's go to an admin
>   for approval first, so the feed stays on-brand.
> - Every clip links back to the item in Olli, where the team can reshare it
>   or write a post from it.
>
> Sync your LinkedIn analytics
> - Open your LinkedIn analytics, and Olli records the numbers LinkedIn's API
>   does not share: impressions on your own posts, profile views, search
>   appearances, and follower and connection counts.
>
> Add your Reddit posts
> - Open one of your Reddit posts, then the toolbar button. Olli reads the
>   numbers in its Post Insights: views, upvotes, comments, shares and more.
> - Choose the workspace and whether you posted as yourself or for your
>   company, and confirm. The post joins your team's analytics and feed.
>
> The extension reads a page only when you clip it or open the toolbar button on
> it, and LinkedIn pages only while you have them open. It does not post,
> comment, vote or send messages for you.
>
> It needs Chrome 123 or later and an Olli account: generate a token in
> Settings → Integrations and paste it into the extension. LinkedIn and Reddit
> must be displayed in English for their numbers to be read.
>
> Olli Social is not affiliated with or endorsed by LinkedIn or Reddit.

**Screenshots** (1280×800, in this order, from `store/screenshots/`):

1. `1-clip-from-the-toolbar.png`: the Clip view with the preview, the selected passage and the note field.
2. `2-clip-from-the-page.png`: the confirmation shown in the page after a right-click clip or the shortcut.
3. `3-in-your-team-feed.png`: the clip in the team's Feed in Olli, opened from the extension's link.
4. `4-connect-your-workspace.png`: connecting the extension with a token.

**Small promo tile** (440×280): `store/screenshots/promo-small-440x280.png`

**Icon:** `icons/icon-128.png` (96px artwork with a 16px transparent margin, as the store asks).

## Privacy practices tab

**Single purpose:**
Lets members of an Olli Social workspace send web content to their team's
Olli feed and record their own LinkedIn and Reddit post analytics in Olli.

**Permission justifications:**

| Permission | Why it is needed |
| --- | --- |
| `storage` | Keeps the person's Olli token and the last sync status on their device. |
| `contextMenus` | Adds "Clip this page", "Clip selection" and "Clip image to Olli" to the right-click menu. |
| `activeTab` | Gives access to the current page only when the person clips it, from the menu, the shortcut or the toolbar button, or opens the toolbar button on a Reddit post. |
| `scripting` | Reads the clipped page's address, title, description tags and selected text, and shows the confirmation in that page. On a Reddit post, reads the post and its Post Insights numbers. Runs only on the tab the person used the extension on. |
| Host `https://www.linkedin.com/*` | Reads the analytics figures shown on the person's own LinkedIn pages. Unchanged from 1.1.2. |
| Host `https://api.ollisocial.com/*` | Sends clips, analytics and Reddit posts to the person's Olli workspace, and the address of a Reddit post they open the extension on, to check whether it is already added. |

**Remote code:** No. All code ships in the package.

**Data usage** (tick these):

- Website content: yes. The address, title, description tags, selected text
  and chosen picture of a page the person clips, the analytics figures on
  their own LinkedIn pages, the text and numbers of a Reddit post they add, and
  the address of a Reddit post they open the extension on.
- Authentication information: yes. The Olli token the person pastes in,
  stored on the device and sent to Olli with each request.
- Everything else (personally identifiable information, health, financial,
  personal communications, location, web history, user activity): no.

**Certifications** (all true):

- Data is not sold or transferred to third parties outside the approved use.
- Data is not used or transferred for purposes unrelated to the single purpose.
- Data is not used or transferred to determine creditworthiness or for lending.

**Privacy policy URL:** `https://ollisocial.com/privacy#browser-extension`
(update it first; see above).

## Test instructions

Paste these in the dashboard. Put the token there, never in this file.

> 1. Click the extension icon, paste the token below and press "Agree and connect".
> 2. Clip: open any article, click the icon and press "Clip to feed".
> 3. Reddit: open any Reddit post, click the icon, untick "Amplify it" and press
>    "Add post to Olli". Reddit shows views and shares only to a post's author,
>    so you will see upvotes and comments only, with a note saying so.
> 4. LinkedIn: open your own LinkedIn analytics. The "LinkedIn analytics" tab
>    shows the last sync.

## What reviewers will see changed

- A Reddit post view in the toolbar popup. No new permissions and no new hosts:
  the post is read through `activeTab` when the person opens the popup on it.
