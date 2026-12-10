# Link in bio: design proposal

> **Build status (2026-12-09).** Phase 0 and Phase 1 are built on branch `ej/feat/link-in-bio`, uncommitted, behind the `link_in_bio` flag and `BIO_PAGE_DOMAIN`. Also built from Phase 2: custom-domain root and plan-gated scheduling. **Not built:** featured posts and the Instagram grid, brand-kit theme, member pages, nightly rollups and CSV, generated OG image cards, MCP/AI tools, the marketing page. Raw rows are pruned at 180 days; analytics read the raw rows. **Decisions (2026-12-09, owner):** the default address is `bio.ollisocial.com/<handle>` on every plan, and a workspace's own Link in bio domain is set up in Link in bio, Address, separately from its short-link domain in Settings, Links (each has its own DNS records and list; a short-link domain no longer shows a page). **Follow-up (2026-12-09):** the brand kit moved from Studio to Settings, Brand (`/v1/workspaces/:id/brand_kit`, open to every plan; the old Studio address still answers). Pages can be drawn in "Your brand" (the kit's colours and fonts, made readable automatically), show the company logo until a picture is chosen, and offer four button styles and four social icon styles with real line-art icons (`shared/bio-icons.json`, shared with the app's preview). A link marked "stand out" is always drawn differently from the others (a star, heavier, and the text colour when the accent equals the button colour). The editor's preview is clickable, and the Links tab offers the accounts this workspace publishes as (the member's own personal accounts plus the one company page chosen per network in Settings, Integrations) as ready-made profile icons. Other pages a connection brings are never offered, and Integrations lists only the pages in use.


Status: scope written 2026-12-08 against `origin/main` aec408d, which already contains the link shortener (PR 252). Read-only worktree: `/Users/ejwhite/Claude/artifacts/olli-link-in-bio`.

## The recommendation in one paragraph

Rails serves each page as plain server-rendered HTML on a domain of its own, such as `bio.ollisocial.com/acme`. Every link on the page is a short link from PR 252, served from the page's own host, so the existing redirect controller counts the click, the existing kill switch can turn it off, and the existing Web Risk check vets it. The page view is recorded when Rails renders the page, with no cookies, no JavaScript and no third-party requests. A Team workspace's own short-link domain (`go.brand.com`) shows its page at the root, using the DNS and Fly certificate flow PR 252 built. Free pages end with "Made with Olli Social", gated by the same plan feature as the Free sign-off in PR 255. The first useful version is about 8–10 engineer-days. The whole plan is about 20–26.

## Contents

1. What users can build
2. Hosting
3. Tracking and analytics
4. Data model, routes and jobs
5. Plans
6. Safety
7. Phases and estimate
8. Open questions for the owner

Appendix: what I found in the code

---

## 1. What users can build

### The page

| Part | What it is | Source |
| --- | --- | --- |
| Profile | Avatar, display name (60 chars), short bio (300 chars, plain text, line breaks kept) | Avatar from the Library (`assets`), an upload, or a connected account's picture copied into storage. Network avatar URLs expire, so they're always copied, never linked |
| Social icons | A row of icons to the workspace's profiles | Pre-filled from `social_accounts.handle` for connected accounts. Users can add networks Olli doesn't post to, such as TikTok, Snapchat, WhatsApp, Spotify, email |
| Links | Buttons with a title, the destination, an optional thumbnail, and an optional "highlight" style for the one that matters most | Thumbnail from a Library asset, or fetched from the destination's `og:image` with the `LinkImage` service that PR 254 also uses |
| Headers | Text dividers that group links ("Shop", "Podcast") | |
| Featured posts | The latest posts Olli published, as cards that open the post on its network | `calendar_events` with `status: published` and an `external_post_url`, from the accounts the admin chooses |
| Instagram post grid | A grid of recent Instagram posts. Each tile opens the link that post mentioned | See below. This is the reason people put a link in their bio at all |

**The Instagram grid** is the part worth building well. Instagram captions don't link, which is why PR 252 leaves Instagram links long (`ShortLinks::Plan::LONG_ON`). An Olli user who writes "link in bio" in a caption today has to swap their bio link by hand. With the grid, each Instagram post Olli publishes that contains a URL adds a tile to the page: the post's image, linked through a short link to that URL. The tile appears when the post is published and stays until the user hides it. Compose can then offer "Add this post's link to my Link in bio" on the Instagram tab.

### Ordering, scheduling and expiry

- Links, headers and the featured-posts block are one ordered list. Drag to reorder; the order is saved as a `position` per item.
- Any link can have a start time, an end time, or both, in the workspace's time zone. Outside that window it isn't on the page and doesn't redirect differently: its short link still works for anyone who saved it.
- A link can be tied to a scheduled post, so it appears when that post publishes. Useful for launches.
- A link can be switched off without deleting it, which keeps its click history.

### Themes

- Five preset themes with fixed, contrast-checked colours (light, dark, warm, mono, bold), each with one of three button shapes.
- **Brand kit:** if the Studio brand kit from PR 253 merges, a page can use the workspace's palette, heading and body fonts, and logo (`workspaces.settings["brand_kit"]`). The theme editor rejects text/background pairs below WCAG AA contrast rather than letting a brand colour make the page unreadable.
- Fonts come from Studio's list of 12 Google Fonts, **self-hosted** as woff2 files. Loading them from Google's servers would send every visitor's IP address to Google, which breaks the "no third parties" promise in section 3.
- No custom CSS, HTML or scripts. That keeps the page fast and closes the easiest route to phishing.

### One page per workspace or per member

Olli is a B2B tool where employees amplify company posts, so both make sense. I recommend:

- **Every workspace gets one page** on every plan. It's the company's page, edited by admins.
- **On Team, each active member can also have a page** (phase 3). The member edits it. An admin can pin company links to the top of every member page and can switch member pages off. This is the employee-advocacy version: a sales rep's LinkedIn bio links to a page with their own links plus the company's current campaign.

The data model supports both from the start (an optional owner on each page), so member pages don't need a migration later.

---

## 2. Hosting

### Where the page is served from: Rails

| Option | For | Against |
| --- | --- | --- |
| **Rails API on Fly (recommended)** | PR 252 already routes requests by hostname, serves customer domains with Fly certificates, rate-limits per IP, stores clicks and has a kill switch. The page data is in the same database. Server-rendered HTML gives crawlers the OG tags and in-app browsers a fast first paint | The API runs in `iad` only, so visitors in Europe or Asia wait for the round trip. Rails isn't a CDN |
| Vite app on Vercel | Shares components with the editor | It's a single-page app: link-preview crawlers (`facebookexternalhit`, LinkedInBot, Twitterbot) don't run JavaScript, so every page would share one title and image. Slower first paint inside Instagram's and TikTok's browsers. Customer domains would need Vercel's domain API, a second domain system |
| Marketing Next.js site on Vercel | Server rendering at the edge, and Vercel sends the visitor's country in a header for free | A separate repo and deploy with no database access, so it would need a new public API. Customer domains would again need Vercel's domain API. Page views would live in one system and link clicks in another |

Rails wins because nearly everything hard about hosting user pages on custom domains was already built for PR 252. The latency cost is shared with short links and has the same fix: more Fly regions later, or a CDN in front once traffic justifies it.

**How it's built:** a controller on `ActionController::Metal`, like `ShortLinkRedirectsController`, with no session, cookies, authentication or JSON. It renders one ERB template with inline CSS (no external stylesheet, so one request draws the page). Images come from storage with long cache lifetimes.

### URL shape

The page and its links need a namespace that doesn't collide with short-link codes. A short link is `/<7 letters and digits>`, and a handle can be seven letters too, so the page can't share `olli.link/<x>` with short links.

| Shape | Verdict |
| --- | --- |
| **`bio.ollisocial.com/acme` (chosen by the owner, 2026-12-09)** | A subdomain of the domain Olli already runs, so there is nothing to buy and it reads as the brand. It is a different host from `app.` and `api.`, and sign-in is by token header, not a parent-domain cookie, so a page can't see anyone's session. The cost: a page reported as abusive could count against `ollisocial.com`'s reputation, which `olli.social` would have kept apart. The Web Risk recheck, the report form and the admin disable are the defence |
| `olli.social/acme` (my first recommendation) | Owned and parked. Keeps page reputation entirely apart from the product domain, which is why I proposed it |
| `olli.bio/acme` | Equally clean, but needs buying |
| `olli.link/@acme` (sharing the short-link domain) | `@` gets turned into a mention or broken by some bio fields. A blocklisting of the domain would take pages and short links down together |
| `ollisocial.com/acme` or `app.ollisocial.com/u/acme` | **No.** User-made pages must never be on a domain that carries Olli's sign-in cookies or its main reputation. One phishing page would put the product domain on blocklists |

On `bio.ollisocial.com`:

- `GET /acme`: the page.
- `GET /acme/k3T9qPz`: a link on the page. It's a `ShortLink` row whose `host` is `bio.ollisocial.com`, so the redirect controller from PR 252 serves it with one change: it accepts the handle prefix and ignores it for the lookup.
- `GET /`: redirects to the marketing site's Link in bio page.
- `GET /robots.txt`: allows pages, disallows `/*/*` (the link redirects).

Links are served from the page's own host, not from `olli.link`. Hovering a link shows the same domain as the page, which looks more trustworthy, and it works before `SHORT_LINK_DOMAIN` is set.

**Per-network copies of the page URL.** The app offers "Copy for Instagram", "Copy for TikTok" and so on, each the page URL with a short source tag: `bio.ollisocial.com/acme?s=ig`. Instagram and TikTok in-app browsers often send no referrer, so this is the only reliable way to tell them apart (section 3). The plain URL works too.

### Custom domains (Team)

- A workspace adds a domain of its own for the page in Link in bio, Address, such as `bio.brand.com`. It shows the page at **the root**: `https://bio.brand.com/`.
- It is **separate from the short-link domain** in Settings, Links (`go.brand.com`). Each has its own list, DNS records (a CNAME to `olli-social-api.fly.dev` and a `_olli-verify` TXT record) and certificate, through the same verification code. A domain has one purpose, set when it's added; a short-link domain never shows a page.
- Links on that page are `bio.brand.com/<code>`, ordinary short links on that host.
- With member pages, the root is the workspace page and members are at `bio.brand.com/~jane`. A tilde can't start a code, so there's no collision.
- When a page has an active custom domain, its canonical URL is the custom domain and `bio.ollisocial.com/acme` redirects there with a 301.
- Plan: the same as before (Team and Custom, `branded_short_links`).

### What Fly needs for `bio.ollisocial.com`

`fly certs add bio.ollisocial.com`, plus a CNAME for `bio` pointing at `olli-social-api.fly.dev` (it's a subdomain, so no apex A or AAAA records are needed). The owner runs this, as with `SHORT_LINK_DOMAIN`. `BIO_PAGE_DOMAIN` is now only an override for another host (staging); without it the page host is `bio.ollisocial.com`. Who can build a page is decided by the `link_in_bio` flag alone. Shortening isn't needed: bio links use the page's own host, so pages work whether or not `SHORT_LINK_DOMAIN` is set.

### Caching, SEO and OG tags

- **No CDN in v1.** Every request reaches Rails, so every view is counted on the server without JavaScript. The rendered HTML is cached in process memory for 60 seconds per page version, the same pattern as the redirect cache, so a busy page costs one indexed lookup and a memory read. Edits appear within 60 seconds; the editor's preview is never cached.
- Responses send an `ETag` and `Cache-Control: no-cache`, so browsers revalidate and repeat visits are still counted (a 304 is counted like a 200).
- If the page has a scheduled link, the cache entry expires at the next start or end time, so links appear and disappear on time.
- **Head tags:** `<title>`, meta description from the bio, `og:title`, `og:description`, `og:image` (the avatar, or a generated card in phase 3), `twitter:card`, `canonical`, and JSON-LD (`Person` or `Organization` with `sameAs` set to the social profiles), which helps the page rank for the brand's name.
- Pages are indexable by default, with a "Hide from search engines" switch that adds `noindex`. Free pages are `noindex` for their first 7 days (section 6).
- Disabled, unpublished and unknown pages return 410 or 404 with `noindex`.

---

## 3. Tracking and analytics

### What's recorded

**A page view**, when Rails renders the page for a `GET`:

| Field | How it's worked out |
| --- | --- |
| `viewed_at` | Server time |
| `source` | First match: the `?s=` tag on the page URL; `utm_source`; the in-app browser named in the user agent (Instagram, TikTok, Facebook, LinkedIn, Threads, Snapchat); the referrer's host, classified; else `direct` |
| `referrer_host` | Host only, never the full referrer URL (same rule as PR 252) |
| `utm_source`, `utm_medium`, `utm_campaign` | From the page URL, each capped at 100 characters |
| `country` | Two-letter code, looked up from the IP address in memory. The IP is then dropped |
| `device` | `mobile`, `tablet`, `desktop`, `other`, the same rule as the redirect controller |
| `in_app` | Which app's browser, when the user agent says |
| `visitor_hash` | See "Unique visitors" below |
| `bot` | True for known crawlers, preview fetchers, empty user agents and browser prefetches |

**A link click** goes through PR 252's redirect controller and lands in `short_link_clicks`. Three nullable columns are added there, which every short link benefits from: `country`, `source` and `visitor_hash`. The page passes its source on through each link (`/acme/k3T9qPz?s=ig`). The redirect accepts `s` only when it's one of the known source keys and otherwise ignores it, so the parameter can't be used to inject anything.

The **click rate** is clicks divided by unique visitors, per page and per link.

### Unique visitors without cookies

The page sets no cookies and runs no scripts, so there's no visitor id to count. Instead, each view stores a hash of the IP address, user agent and page id with a **salt that changes every UTC day**. The salt is kept in `Rails.cache` (Solid Cache, so both machines share it) for 25 hours and then deleted. Within a day the same visitor gets the same hash; across days they can't be linked, and once the salt is gone nobody, including Olli, can work back to an IP address. This is the method Plausible and Fathom use.

If the browser sends `Sec-GPC: 1` or `DNT: 1`, the view is still counted but with no hash.

### Country

Fly doesn't send a country header, so Olli needs a local IP-to-country database. Two free options:

- **DB-IP Lite country** (recommended): CC BY 4.0, no account, monthly updates. The privacy page credits DB-IP.
- MaxMind GeoLite2 Country: more familiar, but needs an account, a licence key in the build, and a weekly refresh under its EULA.

Either is a small `.mmdb` file in the Docker image, read with the `maxmind-db` gem. A shared `Geo::Country.lookup(ip)` serves bio pages and short-link clicks.

### Bot filtering

- Reuse `ShortLinkRedirectsController::BOTS`, moved to a shared module, plus browser prefetch headers (`Sec-Purpose: prefetch`, `Purpose: prefetch`).
- `HEAD` requests aren't recorded.
- Bots still get the full page (preview cards need the OG tags) but their rows are marked `bot: true` and left out of every report.
- Views from the same `visitor_hash` within 30 minutes count once in the reports; the rows are all kept.

### UTM on outgoing links

Bio links reuse the workspace's UTM settings from Settings → Links (`ShortLinks::Utm`), with these values for the dynamic fields:

| Field | Value on a bio link |
| --- | --- |
| `{network}`, `{network_company}` | The visitor's source (`instagram`, `meta`), or `bio` when it's unknown |
| `{campaign}`, `{campaign_id}` | The link's campaign, if the user picked one |
| `{post_id}` | The post, for featured-post and Instagram-grid tiles |
| `{account}`, `{author}`, `{publish_date}`, `{workspace}` | As for posts, with the page owner as author |

Post links have their tags fixed when the post is published. A bio link's destination is fixed when it's saved, but its source changes with every visitor, so the redirect fills in the source fields at click time with the same `Utm.tag` function. `utm_content` defaults to `link-in-bio` when the workspace's template would leave it empty. A destination that already has its own UTM parameters keeps them, unless the workspace setting says "Replace", as for posts.

### Privacy and consent

- No cookies, no local storage, no scripts, no third-party requests (fonts are self-hosted, images come from Olli's storage, no PostHog on public pages).
- The IP address is used in memory for the country and the daily hash, and never stored.
- Because nothing is stored on the visitor's device, no consent banner is needed under the ePrivacy rules. The daily hash is still pseudonymous data under GDPR for the day it can be matched, so the privacy policy should describe it (question 13).
- Every page has a small "Privacy" link in the footer to a visitor privacy page on the marketing site.
- Visitor events are **not** sent to PostHog: they'd multiply event volume and they belong to Olli's customers, not to Olli. PostHog gets product events about the workspace instead: `bio_page_created`, `bio_page_published`, `bio_link_added`, `bio_analytics_viewed`.

### Retention

- Raw view and click rows are kept for 180 days, then deleted by a nightly job.
- A nightly rollup writes daily counts per page and per link, split by source, country and device. Rollups are kept for the life of the page.
- PR 252's `short_link_clicks` has no retention rule yet. The same job should apply 180 days to it.

### What users see in the app

A **Link in bio** item in the sidebar, under publishing, with three tabs:

- **Edit:** profile, social icons and the ordered list on the left; a live phone-sized preview on the right (an iframe of the server-rendered preview, so it's exactly the real page). Each link row has a switch, a schedule popover and its click count for the last 7 days.
- **Analytics:** a row of four numbers (views, unique visitors, link clicks, click rate) with the change from the previous period; a daily chart of views and clicks; a table of links by clicks and click rate; sources; countries; devices. Free shows the last 30 days. Team picks any range and exports CSV.
- **Settings:** handle, custom domain (Team), search-engine switch, theme, and the per-network URLs to copy.

The main **Analytics** page gets a "Link in bio" card (views and clicks this period) and, as a companion, the short-link click numbers PR 252 records but doesn't show yet: clicks per post and per network.

---

## 4. Data model, routes and jobs

### Tables (one guarded migration, `if_not_exists` throughout, as PR 252 did after the April merge)

**`bio_pages`**

| Column | Purpose |
| --- | --- |
| `workspace_id` | Owner |
| `workspace_membership_id` nullable | Set for a member's page; null for the workspace page |
| `handle` citext, unique | The `bio.ollisocial.com/<handle>` name. Defaults to the workspace slug |
| `short_link_domain_id` nullable, unique where set | The custom domain whose root shows this page |
| `status` | `draft`, `published`, `disabled` |
| `display_name`, `bio` | Profile text |
| `avatar_asset_id` | `assets` row |
| `theme` jsonb | Preset, button shape, `use_brand_kit`, palette overrides |
| `settings` jsonb | Featured posts (on, account ids, count), Instagram grid (on, account id), `noindex` |
| `published_at`, `disabled_at`, `disabled_reason` | Lifecycle and kill switch |
| `previous_handle`, `handle_changed_at` | So the old handle redirects for 30 days |

**`bio_items`**: the ordered list.

| Column | Purpose |
| --- | --- |
| `bio_page_id`, `workspace_id` | Owner |
| `kind` | `link`, `header`, `social`, `featured_posts`, `post` (an Instagram-grid tile) |
| `position` integer | Order |
| `title`, `url` | Text and destination |
| `network` | For `social` items: `instagram`, `tiktok` and so on |
| `thumbnail_asset_id` | Optional image |
| `calendar_event_id` nullable | For `post` tiles, and for links tied to a scheduled post |
| `campaign_id` nullable | For the UTM campaign fields |
| `starts_at`, `ends_at` | Schedule |
| `enabled`, `highlighted` | Switches |

**Changes to PR 252's tables**

- `short_links.bio_item_id` (nullable, nullify on delete). A bio link gets a new short link whenever its destination changes, so each destination's clicks stay separate; the item's history is the sum of its short links.
- `short_links.network` gains the value `bio`; `ShortLinks::Utm::NETWORKS` and `COMPANIES` gain it too.
- `short_link_clicks` gains `country` char(2), `source` string and `visitor_hash` string, all nullable.

**`bio_page_views`**: `bio_page_id`, `workspace_id`, `viewed_at`, `source`, `referrer_host`, `utm_source`, `utm_medium`, `utm_campaign`, `country`, `device`, `in_app`, `visitor_hash`, `bot`. Indexes on `(bio_page_id, viewed_at)` and `(workspace_id, viewed_at)`. Inserted with a single `insert` in a rescue, like clicks, so a failed write never breaks the page.

**`bio_daily_stats`**: `bio_page_id`, `bio_item_id` (null for page-level rows), `date`, `source`, `country`, `device`, `views`, `visitors`, `clicks`. Unique on all the dimension columns.

### Public routes (host-constrained, at the top of `config/routes.rb` beside PR 252's)

| Host | Route | Goes to |
| --- | --- | --- |
| `BIO_PAGE_DOMAIN` | `GET /:handle` | `BioPagesController#show` |
| `BIO_PAGE_DOMAIN` | `GET /:handle/:code` | `ShortLinkRedirectsController#show` (handle ignored) |
| `BIO_PAGE_DOMAIN` | `GET /`, `/robots.txt`, anything else | Marketing redirect, robots, 404 |
| Workspace short-link domain | `GET /` | `BioPagesController#show` when a page uses the domain, else today's 404 |
| Workspace short-link domain | `GET /~:member` | A member's page (phase 3) |
| Workspace short-link domain | `GET /:code` | Unchanged |

`ShortLinks::Hosts` learns about `BIO_PAGE_DOMAIN`; Rack::Attack's `short_links/ip` throttle (300 a minute per IP) covers it.

### App API (under `/v1/workspaces/:workspace_id`)

- `GET, POST /bio_pages`; `GET, PATCH, DELETE /bio_pages/:id`; `POST /bio_pages/:id/publish` and `/unpublish`
- `GET /bio_pages/handle_check?handle=`: available or not, and why. Throttled, so it can't be used to list every handle
- `POST /bio_pages/:id/items`; `PATCH, DELETE /bio_items/:id`; `PATCH /bio_pages/:id/items/order` with the ids in order
- `GET /bio_pages/:id/preview`: the page's HTML for the editor iframe, never cached, never counted
- `GET /bio_pages/:id/analytics?from=&to=`: totals, daily series, and breakdowns by link, source, country and device; `.csv` on Team
- Superadmin: `POST /admin/bio_pages/:id/disable` with a reason; `PATCH /admin/bio_pages/:id/handle` to reassign a handle after a dispute. The existing `/admin/short_links/disable` with a `workspace_id` already turns off a workspace's bio links too

Policies: admins edit the workspace page; a member edits their own page; everyone in the workspace can see analytics for the workspace page.

### Services and jobs

- `BioPages::Handles`: normalise, validate, reserved names (section 6)
- `BioPages::Renderer`: ERB template, themes, self-hosted fonts, head tags
- `BioPages::Source`: the source rules above, shared with the redirect
- `BioPages::VisitorHash`: daily salt and hash
- `BioPages::Access`: plan checks, the same shape as `Social::XAccess` and `ShortLinks::DomainAccess`
- `Geo::Country`: IP to country, shared with short links
- `ReferrerClassifierService` gains TikTok, Threads, Bluesky, YouTube, Snapchat and Pinterest. The pixel's reports get them too
- `BioPages::LinkThumbnailJob`: `og:image` through `LinkImage` when a link is added or its destination changes
- `BioPages::SafetyRecheckJob`: daily, below
- `BioPages::AvatarImportJob`: copies a connected account's picture into storage
- `Recurring::BioStatsRollupJob` (nightly) and `Recurring::AnalyticsPruneJob` (nightly, bio views and short-link clicks older than 180 days)

---

### Email sign-up form (added after launch)

An optional form under the links: a name, an email, and wording the admin writes (heading, message, button, thank-you). It is off until the admin turns it on and the page is published.

- **Storage.** `bio_signups` (page, workspace, name, email as `citext`, webhook status, attempts, error). One row per email per page (unique index); signing up again gets the same thank-you and adds nothing, so the form can't be used to find out who is on a list. The form's wording and webhook address live in `bio_pages.settings["form"]`, so there is no second table to keep in step. A page keeps at most 10,000 sign-ups; past that the form says it isn't taking more.
- **Validation.** Name required (100 characters); email must look like `name@domain.tld` (254 characters). The browser checks the same pattern in the editor; the public form is plain HTML (`required`, `type="email"`) and the server is the authority, answering with a small page in the page's own colours that says what to fix. The page still has no script and no cookie.
- **Spam.** A hidden field only a script fills in drops the submission quietly, and `Rack::Attack` allows 20 sign-ups an hour per address. There is no double opt-in: the list is the admin's to use, and the form says so on its face ("Your name and email are shared with <page>"). Anyone who emails the people on it should follow the law that applies to them.
- **Download.** `GET .../bio_page/signups/export` returns a CSV (name, email, signed_up_at) with a byte-order mark so spreadsheets read accents correctly. Cells that start with `=`, `+`, `-`, `@`, tab or return are prefixed with `'` so opening the file runs nothing. Admins only; so are the list, delete and resend, because these are personal details.
- **Webhook.** The admin gives an https address. It is checked when saved and again at every send: https on the standard port, no username or password, a public IPv4 address (same blocked ranges as `PublicWebFetch`) that is looked up once and then pinned for the request, no redirects followed, 5-second timeouts. A POST of JSON (`event`, `id`, `created_at`, `page`, `data.name`, `data.email`, `data.signed_up_at`) is sent by `BioPages::SignupWebhookJob` as soon as the sign-up is saved. The body is signed: `X-Olli-Signature: sha256=` plus the HMAC-SHA256 of `"<X-Olli-Timestamp>.<body>"`. The secret is derived from `secret_key_base` and the page id, so nothing extra is stored; "Make a new one" bumps a counter. A receiver that answers anything but 2xx is tried again over the next hours, up to 5 tries in all; then the sign-up is marked "Not sent" and the admin can send it again from the list. The CSV is always complete whether or not the webhook worked. "Send a test" posts a sample (`event: bio_page.test`) and reports the status that came back.
- **Who sees what.** The public presenter and members see the form's wording only. The webhook address, secret and count are in the API response for admins.
- **Not done.** No double opt-in or confirmation email, no unsubscribe link (nothing is sent from Olli), no extra fields, and no per-network or per-link forms. Plans: the form is available on every plan, like the page itself.

## 5. Plans

New entries in `PlanFeatureService::PLAN_FEATURES`, with a data migration listing them on Team and Custom (as PR 252 did for `branded_short_links`), rows in Billing, `UpgradePrompt` labels, `usePlanFeatures` and the superadmin plans page.

| | Free | Team and Custom |
| --- | --- | --- |
| Workspace page with links, headers, social icons, preset themes | Yes | Yes |
| Featured posts and the Instagram grid | Yes | Yes |
| Every link tracked, with sources, countries and devices | Yes | Yes |
| Analytics history in the app | Last 30 days | Any range, plus CSV |
| "Made with Olli Social" footer | Shown | Removed |
| Custom domain (the root of the short-link domain) | No | Yes, through `branded_short_links` |
| Brand kit theme | No | Yes |
| Scheduled and expiring links, links tied to posts | No | Yes |
| Member pages | No | One per active member (phase 3) |
| Links per page | 30 | 100 |

**Proposed keys:** `bio_scheduling`, `bio_brand_theme`, `bio_member_pages`, `bio_analytics_days` (30 or nil), `max_bio_links` (30 or 100). The footer uses `remove_olli_signoff` from PR 255, so "Team removes Olli's branding" stays one promise across posts and pages (question 4). Custom domains use `branded_short_links` from PR 252, because it's the same domain.

Keeping tracking and breakdowns on Free is deliberate: analytics is what makes someone keep the page, and the page's footer is what brings new sign-ups.

**The footer** reads "Made with Olli Social" and links to `ollisocial.com/link-in-bio?utm_source=bio&utm_medium=referral&utm_campaign=free_footer`. It's part of the server-rendered HTML, so it can't be hidden with CSS, and it sits below the links in a muted style, the way the sign-off sits below the post. It's a growth loop, so the link could also carry the workspace's referral code if the owner wants that.

**Leaving Team:** the page stays up. The footer comes back. The custom domain's root redirects (302) to `bio.ollisocial.com/<handle>`, so links already printed or in bios keep working, mirroring how PR 252 keeps custom-domain short links working. Scheduled links freeze in their current state. Member pages are unpublished, not deleted, and come back on re-subscribing. Analytics older than 30 days are hidden, not deleted.

---

## 6. Safety

A free page on a trusted domain with links on it is exactly what phishers look for. The protections, most of them reused:

**Destinations**

- `ShortLinks::Plan.refusal` on every link: http or https only, no credentials, no private hosts, 2,048 characters at most.
- Web Risk (`ShortLinks::WebRisk`) when a link is saved and when the page is published. An unsafe link can't be saved, with the same message posts get.
- **A daily recheck.** A post's links are checked once, at publish. A bio link stays up for months, and a domain can turn bad after it's added. `BioPages::SafetyRecheckJob` rechecks every enabled bio destination once a day (a "safe" answer is cached for 24 hours for this job). A link that fails is disabled with `disabled_reason: "web_risk"`, which turns its short link off at once (410), and the page's admins get a notification and an email.
- Web Risk's checker fails open today (no key or no answer means "safe"). That's right for posts but weaker for hosted pages. I'd keep it, since blocking every page during a Google outage is worse, and rely on the daily recheck to catch up.

**Kill switches**

- Superadmin can disable one link (existing endpoint), all of a workspace's links (existing), or a page (new). A disabled page returns 410 with "This page has been turned off" and `noindex`.
- Suspending a workspace turns its pages off, through the same `workspaces.suspended_at` join the redirect controller uses.

**Page content**

- Text only, all escaped. No custom HTML, CSS, scripts, iframes or embeds.
- Avatars and thumbnails go through the Library's image types and are served from Olli's storage, never hotlinked.
- A "Report" link in every page footer opens a short form that creates a support ticket with the page id. It's rate-limited per IP.

**Extra friction for Free pages**

- A page can only be published by a user with a confirmed email address (`users.confirmed_at`).
- New Free pages are `noindex` for their first 7 days, so a throwaway phishing page doesn't reach search results before anyone sees it.
- Links per page capped (section 5), and handle changes limited to one a week.

**Domain reputation.** Pages live on `bio.ollisocial.com`, short links on `SHORT_LINK_DOMAIN`, the app on `app.ollisocial.com`. Pages share a registrable domain with the product, so an abuse listing could reach `ollisocial.com`. A blocklisting of one doesn't take down the others, and no Olli sign-in cookie is ever sent to a user-made page. If the app ever moves to `olli.social`, pages must move first.

**Handles**

- Lowercase letters, digits, `_` and `-`; 3 to 30 characters; can't start or end with `-` or `_`. No dots, so a handle can't look like a file (`/favicon.ico`) or a path (`/.well-known`).
- **Reserved:** every first path segment Olli uses or might (`api`, `v1`, `up`, `health`, `ingest`, `admin`, `app`, `login`, `signin`, `signup`, `settings`, `billing`, `help`, `support`, `about`, `privacy`, `terms`, `legal`, `pricing`, `blog`, `docs`, `static`, `assets`, `robots`, `sitemap`, `well-known`, `r`, `go`, `l`, `s`, `u`, `p`); Olli's own names (`olli`, `ollisocial`, `olli-social`, `team`, `staff`); every network name (`instagram`, `tiktok`, `linkedin` and the rest); impersonation words (`official`, `verify`, `verified`, `security`, `account`, `login-help`, `paypal`, `apple`, `google`, `meta`, `bank`); and a profanity list. The list lives in a YAML file so support can add to it without a deploy.
- **Squatting:** a workspace holds one handle for its page (plus one per member page on Team). After a handle changes, the old one redirects for 30 days and nobody else can take it during that time. A handle on a Free page with no sign-in and no views for 12 months is released after two emails. Trademark disputes go to support; a superadmin can reassign a handle, and the change is written to `admin_audit_logs`.

---

## 7. Phases and estimate

Estimates are engineer-days for one person at the pace of the last week's PRs, including specs and the checks (RSpec, RuboCop and Brakeman in Docker, `npm test`, `vite build`).

| Phase | What ships | Days |
| --- | --- | --- |
| **0. Groundwork** | `Geo::Country` with the database in the Docker image; `country`, `source`, `visitor_hash` on `short_link_clicks`; shared bot rules; more networks in `ReferrerClassifierService`; 180-day prune for clicks; a short-link clicks card on Analytics. Useful even if Link in bio waits | 2 |
| **1. Workspace page** | Migration and models; handles and reserved names; `BioPagesController` and renderer with five themes and self-hosted fonts; links, headers, social icons; short links on the page host; view and click tracking; daily hash; Free footer; Web Risk on save and the daily recheck; page kill switch, Report link, Free friction; editor with live preview; Analytics tab (30 days); plan keys and Billing rows; flagged off behind `link_in_bio` until the owner turns it on | 9 |
| **2. Team and posts** | Custom-domain root; brand kit theme (after PR 253); scheduled, expiring and post-tied links; featured posts; Instagram grid and the Compose "add to Link in bio" action; rollups; full history and CSV; leaving-Team behaviour | 7 |
| **3. Members and polish** | Member pages with admin-pinned company links; generated OG image cards; MCP and AI tools (`list_bio_pages`, `get_bio_analytics`); marketing page and pricing row | 5 |
| **Total** | | **about 23, range 20–26** |

**Owner steps, before phase 1 reaches anyone:** `fly certs add bio.ollisocial.com` and a CNAME for `bio` to `olli-social-api.fly.dev`; confirm `WEB_RISK_API_KEY` billing covers a daily recheck; approve the Terms, acceptable-use and privacy text; turn on the `link_in_bio` flag.

**Files shared with open PRs:** `PlanFeatureService`, `db/schema.rb`, `UpgradePrompt`, `usePlanFeatures` and `BillingPage` are also changed by PRs 253, 254 and 255. Phase 1 should start after those merge, or rebase onto them. The brand kit theme depends on PR 253.

---

## 8. Open questions for the owner

Each has my suggested default. Answering "defaults are fine" is enough to start phase 0 and 1.

1. **Domain. Decided 2026-12-09: `bio.ollisocial.com/<handle>`.** Was: `olli.social/<handle>` (owned, parked), buy `olli.bio`, or share the short-link domain? *My default had been `olli.social`, kept apart from the short-link domain and from `ollisocial.com`.*
2. **Pages per workspace or member.** *Default: one workspace page on every plan; Team adds one page per active member in phase 3, with admin-pinned company links.*
3. **Plan split.** Is the table in section 5 right, especially keeping full tracking and the Instagram grid on Free? *Default: yes.*
4. **Footer wording and gate.** "Made with Olli Social", removed by the same `remove_olli_signoff` feature as PR 255's sign-off, or a separate feature? *Default: that wording, same feature.*
5. **Footer referral.** Should the footer link carry the workspace's referral code, so new sign-ups credit them? *Default: no in phase 1; revisit with the referral program.*
6. **Unique visitors.** Count them with the daily-salted hash, honouring GPC and DNT, or show totals only? *Default: hash, as described.*
7. **Country database.** DB-IP Lite or MaxMind GeoLite2, and add country to all short-link clicks too? *Default: DB-IP Lite, for both.*
8. **Retention.** Raw rows 180 days, daily rollups for the life of the page; Free sees 30 days, Team everything. *Default: yes, and the same 180 days for PR 252's clicks.*
9. **Leaving Team.** Page stays up, footer returns, custom-domain root redirects to the Olli URL, member pages unpublished, history hidden rather than deleted. *Default: yes.*
10. **Free abuse friction.** Confirmed email to publish, `noindex` for the first 7 days, Report link on every page. *Default: all three.*
11. **Handle policy.** 30-day hold and redirect after a change, one change a week, release after 12 months with no sign-in and no views, disputes through support. *Default: yes.*
12. **Featured posts.** Which posts can appear: only those Olli published from accounts the admin picks, latest 6, on by default? *Default: yes, company accounts only on the workspace page.*
13. **Legal text.** Terms and acceptable-use additions for hosted pages, and a visitor privacy page covering country, device and the daily hash. Who approves? *Default: I draft them, you approve before launch.*
14. **Web Risk cost.** A daily recheck means one lookup per enabled bio link per day (fewer with caching). Is that within the budget for `WEB_RISK_API_KEY`? *Default: yes, with a 24-hour "safe" cache; I'll check Google's current price before building.*
15. **Where it lives in the app.** A "Link in bio" sidebar item under publishing, or a tab inside Library or Settings? *Default: its own sidebar item.*
16. **Launch.** Behind a `link_in_bio` flag for a few workspaces first, then everyone, with a marketing page and pricing row at phase 2? *Default: yes.*

---

## Appendix: what I found in the code

- **PR 252 is merged** (aec408d). `short_links` has `host`, `code`, `destination_url`, `target_url`, `network`, `calendar_event_id` (optional) and a kill-switch pair. `short_link_clicks` keeps time, network, referrer host, device and a bot flag, with no IP, user agent or visitor id. Clicks aren't shown anywhere in the app yet.
- **Host routing** is a constraint at the top of `config/routes.rb` (`ShortLinks::Hosts`), which matches `SHORT_LINK_DOMAIN` and any `short_link_domains` row that is `active` or `retired`, cached 60 seconds. The root of a workspace domain returns 404 today, which is where the page fits.
- **The redirect** is `ShortLinkRedirectsController` on `ActionController::Metal`: an in-memory cache of `(host, code)` for 60 seconds, one `INSERT` per click in a rescue, 302 with `private, max-age=0`, 404 for unknown and 410 for disabled links or suspended workspaces.
- **Custom domains** prove ownership with a TXT record and point a CNAME at `olli-social-api.fly.dev`; `Fly::Certificates` adds the certificate through `FLY_API_TOKEN`. Gated by `branded_short_links` (Team and Custom) through `ShortLinks::DomainAccess`.
- **UTM** settings are nine parameters with dynamic fields (`ShortLinks::Utm`), stored in `workspaces.settings["utm"]` and fixed into `target_url` at publish.
- **Web Risk** (`ShortLinks::WebRisk`) uses Google's Lookup API with a 3-second timeout and fails open; verdicts are cached (safe 30 minutes, unsafe until Google's expiry, at most a day).
- **Rack::Attack** throttles short-link hosts at 300 requests a minute per IP and leaves them out of the general `req/ip` throttle.
- **Plan gating** is a key in `PlanFeatureService::PLAN_FEATURES` plus a small module with `allowed?` and `check!` (`Social::XAccess`, `ShortLinks::DomainAccess`). PR 255 adds `remove_olli_signoff` and `Social::Signoff`.
- **The pixel** (`PixelController`) stores the full user agent, an anonymised IP and a visitor id in `page_views`, and `visitor_sessions` can hold emails and enrichment. Link in bio should not reuse it: it keeps more than a public page should.
- **No country lookup exists** anywhere in the app, and Fly sends no country header.
- **`ReferrerClassifierService`** knows LinkedIn, X, Facebook, Instagram and four search engines, but not TikTok, Threads, Bluesky or YouTube.
- **Profiles:** `social_accounts` has `handle` and `avatar_url`; `users` has `display_name`, `job_title` and `photo_url`; `workspaces` has `slug` (unique citext) and `logo_url`.
- **Library:** `assets` (with `thumbnail_url`); PR 254 adds stored thumbnails and an `og:image` job built on `LinkImage` and `PublicWebFetch`.
- **Studio brand kit** (PR 253): `Studio::BrandKit` in workspace settings with palette keys `primary`, `secondary`, `accent`, `text`, `background`, heading and body fonts from 12 Google Fonts, and a logo asset.
- **Hosting:** the Vite app is on Vercel (`vercel.json` rewrites everything to `index.html`, so it can't serve per-page OG tags); the API is the Fly app `olli-social-api` in `iad` with two machines always running. `olli.social` is owned and shows a parking page.
- **Pricing:** Team is $99 a month with additional users at $29 a month. The marketing site doesn't mention Link in bio.
