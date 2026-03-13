# RSS Feeds Feature — Design Spec

**Date:** 2026-03-13
**Status:** Implemented
**Branch:** ej/feat/rss-feeds

## Context

Workspace users need a way to surface content from their owned blogs, news wires, and other RSS sources directly within Olli's compose and campaign workflows. This feature lets workspace admins register RSS feeds, automatically syncing recent articles, and surfacing them as a clickable gallery in the compose view and as AI-generation context in campaigns.

## Scope

Five user-facing capabilities:

1. **Feed management** — Workspace admins add/remove RSS feeds in Workspace Settings
2. **Compose gallery** — All workspace members see a chronological gallery of recent articles (OG image, title, description, link); articles show `campaign_ids` on each item indicating associations
3. **Library integration** — Each new RSS article is automatically added to the Library as a `link`-type asset
4. **Campaign scoping** — RSS feeds can be associated with campaigns (many-to-many); the AI "Write a post about the latest article" prompt receives the article URL
5. **Hourly sync** — Feeds are polled every hour via Solid Queue; admins can trigger a force-sync

## Data Model

### `rss_feeds`
- id (uuid), workspace_id (FK), created_by_id (FK → users), url, name, sync_status (enum: idle/pending/syncing/success/error), last_synced_at, error_message, timestamps
- UNIQUE: [workspace_id, url]

### `rss_feed_items`
- id (uuid), rss_feed_id (FK), workspace_id (denormalized), asset_id (FK → assets, nullable), guid, url, title, description (text), og_image_url, og_fetched_at, published_at, timestamps
- UNIQUE: [rss_feed_id, guid]
- INDEX: [workspace_id, published_at]

### `campaign_rss_feeds`
- id (uuid), campaign_id (FK), rss_feed_id (FK), timestamps
- UNIQUE: [campaign_id, rss_feed_id]

## Key Implementation Notes

- SSRF guard: `RssFeedService#validate_url!` rejects loopback, RFC-1918, and link-local addresses before any HTTP request
- OG scraping capped at 10 items per sync to keep sync time bounded
- `RssFeedSyncService` wraps item + asset creation in a single transaction; errors on individual items are logged but don't abort the whole sync
- `RssFeedSyncJob` uses `limits_concurrency` keyed on `rss_feed_sync_feed_{id}` or `rss_feed_sync_workspace_{id}`
- `RssFeedSyncAllJob` runs every hour at minute 30 (config/recurring.yml)
- `Ai::ArticlePostService` reuses `RssFeedService::BLOCKED_CIDRS` for SSRF protection on article URLs
- N+1 prevention in compose gallery: controller uses `includes(rss_feed: :campaign_rss_feeds)`

## API Endpoints

```
GET    /api/v1/workspaces/:id/rss_feeds
POST   /api/v1/workspaces/:id/rss_feeds
PATCH  /api/v1/workspaces/:id/rss_feeds/:id
DELETE /api/v1/workspaces/:id/rss_feeds/:id
POST   /api/v1/workspaces/:id/rss_feeds/:id/sync
GET    /api/v1/workspaces/:id/rss_feed_items
GET    /api/v1/workspaces/:id/rss_feed_items/:id
GET    /api/v1/workspaces/:id/campaigns/:id/rss_feeds
POST   /api/v1/workspaces/:id/campaigns/:id/rss_feeds
DELETE /api/v1/workspaces/:id/campaigns/:id/rss_feeds/:id
POST   /api/v1/workspaces/:id/ai/generate  (+ optional article_url param)
```

## Files Created

- db/migrate/..._create_rss_feeds.rb
- db/migrate/..._create_rss_feed_items.rb
- db/migrate/..._create_campaign_rss_feeds.rb
- db/migrate/..._add_source_url_to_assets.rb
- app/models/rss_feed.rb
- app/models/rss_feed_item.rb
- app/models/campaign_rss_feed.rb
- app/services/rss_feed_service.rb
- app/services/rss_feed_sync_service.rb
- app/services/ai/article_post_service.rb
- app/jobs/rss_feed_sync_job.rb
- app/jobs/rss_feed_sync_all_job.rb
- app/policies/rss_feed_policy.rb
- app/policies/rss_feed_item_policy.rb
- app/policies/campaign_rss_feed_policy.rb
- app/serializers/rss_feed_serializer.rb
- app/serializers/rss_feed_item_serializer.rb
- app/controllers/api/v1/rss_feeds_controller.rb
- app/controllers/api/v1/rss_feed_items_controller.rb
- app/controllers/api/v1/campaign_rss_feeds_controller.rb

## Files Modified

- app/models/workspace.rb (added has_many :rss_feeds)
- app/models/campaign.rb (added has_many :campaign_rss_feeds, :rss_feeds)
- app/controllers/api/v1/ai_controller.rb (article_url support)
- config/routes.rb (RSS routes)
- config/recurring.yml (hourly sync schedule)
- Gemfile + Gemfile.lock (feedjira gem)
- CLAUDE.md (Flipper → PostHog fix, new services documented)
