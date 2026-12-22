# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Olli Social** — a multi-tenant B2B social selling platform. Marketing teams add company members, create campaigns with guardrails, and coordinate LinkedIn posting across their org. The platform provides analytics, gamification (leaderboard + incentives), Chrome extension-based metric capture, AI content generation, and VIP/influencer profile tracking.

**Monorepo structure:**
- **Backend:** Rails 8 API-only (`app/`, `config/`, `db/`, `spec/`)
- **Frontend:** React + TypeScript + Vite (`src/`, `index.html`, `vite.config.ts`)
- **Chrome Extension:** MV3 extension for LinkedIn metric scraping (`extension/`)

## Stack

### Backend
- Ruby 3.4 (YJIT) / Rails 8 API-only
- PostgreSQL 16 (`pgcrypto` UUIDs, `citext`)
- Solid Queue, Solid Cache, Solid Cable (no Redis)
- Auth: Devise + devise-jwt (Bearer token, 24h, denylist revocation)
- OAuth: OmniAuth Google SSO + LinkedIn + Twitter + Slack
- Authorization: Pundit (roles: admin, member, influencer, vip)
- Feature Flags: PostHog (`FeatureFlagService.enabled?("flag", workspace: ws)`)
- Observability: PostHog product events, error tracking, logs and AI observability (`config/initializers/posthog.rb`)
- Billing: Stripe
- Serialization: jsonapi-serializer
- Pagination: Pagy (default 25, max 100)
- Encryption: attr_encrypted (AES-256-GCM) for OAuth tokens
- File Storage: Active Storage (S3 in prod)
- Email: Action Mailer. All outbound email goes through PostHog's transactional API (`PosthogEmailDelivery`); inbound goes to the PostHog support inbox. Don't add another email provider
- AI: ruby-pi `~> 0.1.5` for avatar agents; Anthropic (Claude) + Google Gemini and OpenAI for content services
- Deployment: Fly.io (`fly deploy --app olli-social-api`)

### Frontend
- React 18 + TypeScript + Vite
- TanStack Query for data fetching
- Zustand for global state (auth store, workspace store)
- Tailwind CSS + shadcn/ui components
- Recharts for data visualization
- React Router v6 (lazy-loaded routes)
- Deployment: Vercel

### Chrome Extension
- Manifest V3
- Content scripts scrape LinkedIn pages + intercept Voyager API calls
- Background service worker sends snapshots to `/api/v1/extension/analytics`
- Auth: custom extension token (NOT JWT)

## Commands

```bash
# Backend
bundle install
rails db:create db:migrate db:seed
rails server -p 3000
bundle exec rspec                    # all tests
bundle exec rspec spec/services/ai/avatar_service_spec.rb  # targeted ruby-pi avatar tests
bundle exec rubocop                  # lint
bundle exec brakeman                 # security

# Frontend
npm install
npm run dev                          # Vite dev server (port 3001)
npm run build                        # production build
npm run lint                         # ESLint

# Deploy
fly deploy --app olli-social-api     # backend to Fly.io
# Frontend auto-deploys via Vercel on push to main
```

## Architecture

### Multi-Tenancy (CRITICAL)

Every workspace-scoped resource has a `workspace_id`. **Always scope through the workspace:**

```ruby
current_workspace.campaigns.find(params[:id])  # CORRECT
Campaign.find(params[:id])                      # WRONG — never do this
```

Controllers resolve `current_workspace` from `params[:workspace_id]` (accepts slug or UUID).

### Controller Hierarchy

```
ApplicationController (authenticate_user!, error handling)
└── Api::V1::BaseController (workspace resolution, pagination, render helpers)
    ├── Api::V1::Auth::* (Devise sessions/registrations/OAuth)
    ├── Api::V1::Admin::* (require_superadmin!)
    ├── Api::V1::Ai::* (AI content generation, Avatar chat, voice)
    └── Api::V1::* (workspace-scoped resource controllers)
```

`BaseController` provides: `render_paginated`, `render_resource`, `render_error`, `require_workspace_admin!`, `require_superadmin!`

### Service Layer

Business logic in `app/services/`. Controllers delegate, never contain business logic.

**Core services:**
- `WorkspaceService` — workspace CRUD, invitations, member management
- `CampaignService` — campaign creation with assignments, ICPs, industries
- `TeamService` — team CRUD with auto-membership
- `NotificationService` — notifications + ActionCable broadcast
- `FeatureFlagService` — PostHog flag evaluation with local overrides (workspace-scoped)
- `UsageTrackingService` / `UsageEnforcementService` — quota checking
- `RssFeedService` / `RssFeedSyncService` — RSS ingestion with SSRF guard

**AI services (`app/services/ai/`):**
- `BaseService` — provider config, fallback routing, usage logging, and `observe_generation` around every provider call
- `Observability` — builds PostHog `$ai_generation`, `$ai_span` and `$ai_trace` events; `ObservedRubyPiProvider` does the same for the avatar agent
- `AnthropicService` / `GeminiService` / `OpenaiService` — LLM providers (return `{ content:, input_tokens:, output_tokens:, input_messages:, output_content: }`). `OpenaiService` calls the Responses API and has no `generate_with_tools`
- `ModelCatalog` — allowlist of provider/model ids; the first id per provider is its default. A provider needs an entry here, in `BaseService::PROVIDER_CONFIGS` and in `BaseService#service_for`
- `ContentGenerationService` — post generation, improvement, variations, hashtags, analysis
- `CampaignGenerationService` — campaign-specific content with ICP/industry context
- `AvatarService` — conversational AI backed by ruby-pi `~> 0.1.5` (Agent/Core loop, Gemini primary, Claude fallback, tool calls, compaction, streaming events)
- `ArticlePostService` — generates posts from article URLs
- `VoiceService` — TTS/STT

**LinkedIn services (`app/services/linkedin/`):**
- `OauthService` — OAuth flow + token refresh
- `ApiClient` — HTTP client with token management
- `PostService` — create/fetch posts, fetch metrics (socialActions + org share stats)
- `MemberAnalyticsService` — member post analytics (requires restricted `r_member_postAnalytics` scope — NOT available without LinkedIn Partner approval)
- `SyncService` — imports LinkedIn posts into calendar_events (company Page posts; a member's own posts need the closed `r_member_social` permission and are skipped without it)
- `OrganizationService` — fetch managed LinkedIn pages

**PostHog services:**
- `PosthogService` — product events through the posthog-ruby client
- `PosthogPromptsService` — fetches AI prompts from PostHog prompt management
- `PosthogSupportIdentity` — signs the user's ID for PostHog Support identity verification (see Known Architectural Decisions)

**Avatar ruby-pi integration:** `Ai::AvatarService` uses ruby-pi `~> 0.1.5`. Construct agents
with `messages:` and `user_data:` directly; do not manually mutate `agent.state.messages`.
Thread `RubyPi.configuration` into `RubyPi::LLM.model` and `RubyPi::LLM::Fallback` at construction
time. Keep the base avatar prompt separate from workspace context: Olli-specific context belongs
in `Transform.inject_workspace_context` / `inject_user_preferences`, while ruby-pi owns Gemini
`systemInstruction` formatting, tool-result `functionResponse` formatting, deep symbolization of
tool arguments, streaming fallback, and compaction summary roles. Persisted database tool messages
are collapsed into assistant text when replaying history because the DB does not store full
provider tool-use IDs. Optional ElevenLabs `audio_chunk` SSE is emitted by Olli after the final
assistant response, not through ruby-pi's closed agent event list.

**Circuit breaker wiring:** `GeminiService` and `AnthropicService` each expose a private
`circuit_breaker` method that returns the corresponding entry from
`Rails.application.config.circuit_breakers` (`:gemini` / `:anthropic`). This follows the
same pattern used by `Linkedin::ApiClient`. Circuit breaker instances are created in
`config/initializers/circuit_breakers.rb`. Avatar chat uses ruby-pi provider retry/fallback
behavior instead of these service-level circuit-breaker wrappers.
- `PosthogProxyController` — reverse proxy at `/ingest/*` for ad-blocker bypass, to `POSTHOG_INGEST_HOST`. The only part of `api/` it opens is the support widget API (`api/conversations/v1/widget/*`)

### Social Publishing

- `SocialAccount` is one destination: a personal profile or a company page on LinkedIn, X, Facebook (Pages only) or Instagram (professional accounts only). One `Integration` (OAuth grant) can own several.
- New posts go only to `SocialAccount.destinations_for`: the member's personal accounts and the one company page per network the workspace chose (`Social::CompanyPages`). `available_to` lists every account for Settings. Events keep the account they already have.
- A `CalendarEvent` with a `social_account_id` is published at `scheduled_for`; without one it is a planning entry and is never sent.
- `Social::Dispatcher` (recurring, every minute) claims due events exactly once; `Social::Publisher` sends them through `Social::Publishers::*`. Failed or interrupted sends are never retried automatically.
- Personal accounts are usable only by their owner; company accounts by their connector and workspace admins (`SocialAccount#usable_by?`).
- Never put `Faraday::Error#message` in a log, redirect or response; use `Social::ErrorMessage.from`.

### Background Jobs (Solid Queue)

Queues: `integrations`, `analytics`, `billing`, `mailers`, `enrichment`, `default`, `low_priority`

Key jobs:
- `LinkedinSyncJob` — imports LinkedIn posts + syncs per-post metrics
- `PosthogEventJob` — sends AI observability events, which are too large for the SDK (32 KB limit)
- `NightlyAggregationJob` — workspace analytics rollup
- `StripeWebhookJob` — processes billing events
- `RssFeedSyncAllJob` — hourly RSS feed sync (recurring)
- `FollowerSnapshotJob` — daily follower count recording (recurring)

### Analytics Data Flow

**Impressions and engagement come from two sources:**
1. **LinkedIn API** (`socialActions` endpoint) — provides likes, comments, shares. Does NOT provide impressions for personal posts (restricted scope).
2. **Chrome Extension** — scrapes impressions from LinkedIn DOM + intercepts Voyager API calls. Sends `post_impressions` snapshots to `extension_analytics_snapshots` table.

The analytics controller (`AnalyticsController#linkedin_stats`) reads `linkedin_metrics` from `calendar_events` first, then falls back to `extension_analytics_snapshots` for impressions when API data is zero.

**PostHog LLM Analytics:**
Every provider call sends `$ai_generation` (model, provider, tokens, latency in SECONDS, errors; PostHog derives price) through `Ai::Observability`. A new provider must wrap its request in `observe_generation` and implement `describe`. Public service methods call `Ai::Observability.start_trace` first. `$ai_session_id` is the conversation ID for the avatar.

### Chrome Extension Architecture

Located in `extension/`. Key files:
- `manifest.json` — MV3 manifest, declares content scripts and background service worker
- `background.js` — service worker, stores the token, sends and retries snapshots via the `X-Olli-Extension-Token` header
- `content-scripts/page-interceptor.js` — runs in the page's MAIN world and forwards LinkedIn Voyager responses
- `content-scripts/collector.js` — isolated world; follows LinkedIn's in-app navigation and reads impression lines and dashboard tiles
- `lib/parsers.js` — pure extraction rules (`node --test extension/test/*.test.js`)
- `lib/reddit.js` + `popup/reddit.js` — adds a Reddit post a member chooses, with its Post Insights numbers (`PostImports::RedditPost`). Reddit is import-only: `CalendarEvent::IMPORT_ONLY_PLATFORMS`
- `popup/` — extension popup UI for token setup

Extension tokens are managed via `ExtensionToken` model. Users generate a token in app settings (`ExtensionTokenCard` component), paste it into the extension popup. The extension then authenticates all API calls with `X-Olli-Extension-Token: <token>` header (validated by `ExtensionController`, NOT Devise JWT).

### Frontend Architecture

- **API layer** (`src/api/`): Axios-based `apiClient` with JWT interceptor, one file per resource
- **Hooks** (`src/hooks/`): TanStack Query wrappers per domain (`useAnalytics`, `useCampaigns`, `useAuth`, etc.)
- **Pages** (`src/pages/`): Lazy-loaded route components organized by feature area
- **Components** (`src/components/`): Shared UI (`shared/`), feature-specific, layout, auth
- **State**: Zustand stores for auth (`useAuthStore`) and workspace (`useWorkspace`)
- **Feature flags**: `FlaggedRoute` component wraps routes requiring specific PostHog flags (`analytics`, `leaderboard`, `amplify`, etc.)

Key pages:
- `AnalyticsPage` — post metrics, impressions (extension fallback), EMV
- `LeaderboardPage` — streaks, badges, gamified ranking
- `CampaignDetailPage` — campaign performance tab
- `IncentivesPage` — member point redemption + admin approval
- `TrackedProfilesPage` — VIP investors/advisors + influencer partnerships

### API Response Format

```json
// Single resource
{ "data": { "id": "", "type": "", "attributes": {} } }

// Paginated list
{ "data": [...], "meta": { "page": 1, "per_page": 25, "total_count": 100, "total_pages": 4 } }

// Error
{ "error": { "code": "", "message": "", "details": {} } }
```

### Database Conventions

- All primary keys: UUIDs via `pgcrypto`
- `citext` for email/slug columns
- OAuth tokens encrypted with `attr_encrypted`
- `WorkspaceMembership` roles: admin, member, influencer, vip
- 90 migrations in `db/migrate/`
- Key tables: `workspaces`, `workspace_memberships`, `campaigns`, `campaign_assignments`, `calendar_events`, `extension_analytics_snapshots`, `extension_tokens`, `incentive_rewards`, `point_redemptions`, `tracked_profiles`, `leaderboard_entries`

## Key Environment Variables

### Backend (Fly.io)
```
DATABASE_URL
SECRET_KEY_BASE
DEVISE_JWT_SECRET_KEY
ENCRYPTION_KEY
STRIPE_SECRET_KEY, STRIPE_WEBHOOK_SECRET
ANTHROPIC_API_KEY, GOOGLE_GEMINI_API_KEY (canonical; GEMINI_API_KEY accepted as deprecated fallback)
OPENAI_API_KEY (only needed when OpenAI is chosen as a provider in Super Admin)
POSTHOG_API_KEY=phc_...
POSTHOG_HOST=https://us.posthog.com
POSTHOG_INGEST_HOST=https://us.i.posthog.com
POSTHOG_PERSONAL_API_KEY=phx_...
POSTHOG_PROJECT_ID=<numeric>
POSTHOG_SECRET_KEY=phs_... (sends email through PostHog)
EMAIL_FROM (sender; a verified PostHog sender domain)
SUPPORT_EMAIL (PostHog support inbox address, receives sales inquiries; ADMIN_EMAIL until set)
POSTHOG_SUPPORT_IDENTITY_SECRET (optional; PostHog Support's identity verification secret, so tickets follow a user across browsers)
AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_BUCKET
FRONTEND_URL (for CORS)
```

### Frontend (Vercel)
```
VITE_API_URL=https://api.ollisocial.com/v1
VITE_POSTHOG_KEY=phc_...
VITE_POSTHOG_HOST=https://api.ollisocial.com/ingest
```

## Development Seed Data

After `db:seed`:
- Admin: `admin@olli.social` / `password123!` (superadmin)
- Member: `member@olli.social` / `password123!`
- Workspace: `olli-demo`
- Plans: Free, Team ($29/user/mo), Custom ($49/user/mo)
- Feature flags enabled by default

## Code Style & Conventions

### Engineering Philosophy
- **Search before building** — always grep for existing patterns in `app/services/`, `app/policies/`, `app/serializers/` before creating new ones
- **Consistency over cleverness** — match existing patterns exactly
- **Single responsibility** — controllers delegate to services; services contain business logic
- **Early returns** — reduce nesting by handling edge cases first
- **No global queries** — always scope through workspace
- **No bare rescues** — rescue specific exception classes
- **Comments explain WHY, not WHAT** — no change-tracking language in comments

### Rails Patterns
- Service objects in `app/services/` for anything beyond simple CRUD
- Pundit policies in `app/policies/` for authorization
- jsonapi-serializer in `app/serializers/` for API responses
- Pagy for pagination (use `render_paginated` helper)
- Background jobs for anything that can be async

### Frontend Patterns
- One API file per resource domain in `src/api/`
- TanStack Query hooks in `src/hooks/` — never fetch in components directly
- shadcn/ui components — don't reinvent buttons, cards, dialogs, etc.
- Lazy-load all page components in `App.tsx`

### Git Conventions
- Branch: `{developer}/{type}/{description}` (e.g., `ej/feat/campaign-archive`)
- Commits: conventional commits (`feat:`, `fix:`, `chore:`, `docs:`, `refactor:`)
- PR titles: `Add campaign archiving` or `[ENG-1042] Fix JWT expiry on token refresh`

### Migration Best Practices
- Always use `rails generate migration` (never create manually)
- UUID foreign keys: `add_reference :table, :col, type: :uuid, foreign_key: true`
- Add indexes for foreign keys and composite queries
- Data migrations in separate files from schema changes
- Test both directions: `rails db:migrate && rails db:rollback && rails db:migrate`

## Known Architectural Decisions

1. **PostHog feature flags** — `FeatureFlagService` evaluates them server-side with the workspace ID as distinct ID. Local `FeatureFlagOverride` rows win.
2. **Chrome extension for LinkedIn impressions** — LinkedIn's `r_member_postAnalytics` requires partner approval. The extension intercepts Voyager API calls as a workaround.
3. **PostHog reverse proxy** — `/ingest/*` routes through Rails to bypass ad blockers, to `us.i.posthog.com`. Under `api/` only the support widget API passes.
4. **AI provider fallback** — Avatar chat uses ruby-pi fallback (Gemini primary, Claude fallback) and emits `provider_fallback` during streaming so clients clear partial primary output. Legacy content services use app-level service fallback/circuit breakers, and fall back to the provider chosen in Super Admin (or `BaseService::DEFAULT_FALLBACKS` when that choice is missing or is the provider that failed).
5. **Gemini API key resolution** — `GeminiService` reads `GOOGLE_GEMINI_API_KEY` (canonical). If absent, it falls back to `GEMINI_API_KEY` with a deprecation warning. Missing or blank keys raise `ProviderError` at initialization.
6. **Extension auth is separate from JWT** — Chrome extension uses a custom `extension_token` (not Devise JWT). Validated in `ExtensionController` via `X-Olli-Extension-Token` header.
7. **`$ai_latency` in SECONDS** — PostHog expects seconds, not milliseconds. `Ai::Observability` takes seconds.
8. **Workspace resolved by slug or UUID** — `current_workspace` in `BaseController` accepts both. Frontend always passes workspace slug in API calls.
9. **Support tickets and identity** — `/support` talks to PostHog Support through posthog-js. With `POSTHOG_SUPPORT_IDENTITY_SECRET`, `GET /v1/profile/support_identity` signs the signed-in user's ID (HMAC-SHA256, hex), `src/lib/supportSignIn.ts` passes it to `posthog.setIdentity`, and PostHog finds tickets by user on any device. Without it, or if the request fails, tickets stay with the browser (`claimSupportSession` keeps two users of one browser apart). The hash never expires, so it is refused to API keys and to impersonating admins, filtered from Rails logs, and redacted from session replays.

## Common Pitfalls

- **Don't block requests on PostHog** — capture through `PosthogService` or `Ai::Observability`; never `perform_now`
- **Don't assume LinkedIn API returns impressions** — personal post impressions require restricted scope; fall back to `extension_analytics_snapshots`
- **Don't forget workspace scoping** — every query must go through `current_workspace`
- **`posthog.reset()` deletes the browser's support ticket key** — sign out through `resetPostHog`, which keeps it
- **Don't mix up PostHog hosts** — ingest (`us.i.posthog.com`) is for event capture; app host (`us.posthog.com`) is for API/feature management
- **AI services return hashes, not strings** — `generate_text` returns `{ content:, input_tokens:, output_tokens:, input_messages:, output_content: }`
- **Do not reintroduce old ruby-pi Gemini workarounds** — ruby-pi `~> 0.1.5` owns `systemInstruction`, Gemini `functionResponse`, deep-symbol tool args, compaction summary roles, provider config threading, and streaming fallback. Keep only Olli business context injection and DB history normalization in app code.
- **AI workspace controller uses `instruction` (singular), not `instructions`** — the `improve` endpoint param is `instruction` to match `ContentGenerationService#improve_post(instruction:)` and the frontend `ImprovePostInput`
- **AI workspace controller response shapes must match `src/api/ai.ts` types** — `generate` returns `{ content, tokens_used }`, `improve` returns `{ content }` (no tokens_used), `variations` returns `{ variations: [{content}] }`, `hashtags` returns `{ hashtags: string[] }`, `analyze` returns `{ score, suggestions, strengths }` (no `analysis` wrapper), `campaign_generate` returns `{ recommendations, tokens_used }`
- **Campaign generation uses `CampaignGenerationService`, not `ContentGenerationService`** — the `campaign_generate` action calls `CampaignGenerationService#generate_for_campaign`, not a method on the content service
- **AI controller error handling rescues only operational errors** — `rescue_from` handles `QuotaExceededError` (429), `RateLimitError` (429), `ProviderError` (503), `Faraday::Error` (503), and `JSON::ParserError` (422). Programmer errors (`NoMethodError`, `NameError`, etc.) are never rescued
- **Extension token != JWT** — ExtensionController skips Devise auth and validates `X-Olli-Extension-Token` directly
- **`$ai_latency` must be in seconds**
- **Report errors you handle yourself** with `Rails.error.report(e, handled: true)`; only unhandled ones are captured automatically

## Recent Fixes (Production Error Resolution)

### New Route: `GET /v1/workspaces/:id/points/balance`
- Controller: `Api::V1::PointsController#balance`
- Returns `{ data: { available_points, total_earned, total_redeemed } }` for current user
- Authorized via `WorkspaceMemberPolicy` (any workspace member can view own balance)

### Migration Fixes (UUID Type Consistency)
All Phase 6 migrations (20260314000001–20260314000008) were updated to use:
- `id: :uuid, default: -> { "gen_random_uuid()" }` for primary keys
- `type: :uuid` on all `t.references` that point to UUID tables (users, workspaces, campaigns, etc.)

Affected tables: `follower_snapshots`, `extension_tokens`, `extension_analytics_snapshots`,
`user_streaks`, `user_achievements`, `incentive_rewards`, `user_point_balances`,
`point_redemptions`, `tracked_profiles`, `calendar_events.campaign_id`

### Workspace Model Associations Added
- `has_many :incentive_rewards`, `has_many :point_redemptions`, `has_many :user_point_balances`
- `has_many :tracked_profiles`, `has_many :compose_prompts`, `has_many :writing_samples`
- `has_many :follower_snapshots`, `has_many :user_streaks`, `has_many :user_achievements`

### Pundit PolicyScope Fixes
- `AmplificationPostsController` and `RssFeedItemsController` now skip `verify_policy_scoped`
  on `index` since they use `authorize` with a new record rather than `policy_scope`

### ExtensionToken Model Fix
- Added `attr_reader :raw_token` and updated `generate_token` to set `@raw_token`
  so the create action can return the plaintext token once

### Frontend: ComposePage Null Guard
- `aiUsage.current_month_tokens.toLocaleString()` and `aiUsage.monthly_token_limit.toLocaleString()`
  now use `?? 0` fallback to prevent `TypeError` when fields are undefined/null

