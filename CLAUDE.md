# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 1. Project Overview

**Olli Social** is a multi-tenant B2B social selling platform. Marketing teams add company members, create campaigns with guardrails, and coordinate LinkedIn posting across their organization. The platform provides analytics, gamification (leaderboard and incentives), Chrome extension-based metric capture, AI content generation, and VIP/influencer profile tracking.

**Users:** Marketing teams, sales teams, and individual professionals managing their LinkedIn presence at scale.

**Stage:** Pre-production hardening. An adversarial audit identified 32 findings (5 Critical, 9 High, 10 Medium, 8 Low) that must be resolved before production deployment.

**Monorepo structure:**
- **Backend:** Rails 8 API-only (`app/`, `config/`, `db/`, `spec/`)
- **Frontend:** React 19 + TypeScript + Vite (`src/`, `index.html`, `vite.config.ts`)
- **Chrome Extension:** MV3 extension for LinkedIn metric scraping (`extension/`)

---

## 2. Tech Stack

| Layer | Technology | Details |
|-------|-----------|---------|
| Backend Framework | Ruby on Rails 8 | API-only mode |
| Language (Server) | Ruby 3.4.1 | YJIT enabled in production |
| Database | PostgreSQL 16 | `pgcrypto` UUIDs, `citext` extensions |
| Background Jobs | Solid Queue | Redis-free, runs in Puma via `SOLID_QUEUE_IN_PUMA=true` |
| Caching | Solid Cache | Redis-free |
| WebSockets | Solid Cable (Action Cable) | Redis-free |
| Authentication | Devise + devise-jwt | Bearer token, 24h expiry, denylist revocation |
| API Key Auth | Custom (`ApiKey` model) | BCrypt digest, `olli_sk_` prefix, `X-API-Key` header |
| Authorization | Pundit | Roles: admin, member, influencer, vip |
| Feature Flags | Flipper | `FeatureFlagService.enabled?("flag", workspace: ws)` |
| Billing | Stripe | Subscriptions, checkout, portal, webhooks |
| Serialization | jsonapi-serializer | JSON:API format |
| Pagination | Pagy | Default 25, max 100 |
| Encryption | attr_encrypted | AES-256-GCM for OAuth tokens |
| File Storage | Active Storage | AWS S3 in production |
| Email | Resend | Transactional and lifecycle emails |
| AI Providers | Google Gemini (primary), Anthropic Claude (fallback) | Automatic failover |
| HTTP Client | Faraday + faraday-retry | With retry logic |
| RSS Parsing | Feedjira | Feed ingestion with SSRF guard |
| Rate Limiting | Rack::Attack | Auth endpoints throttled |
| Security Scanning | Brakeman, bundler-audit | Static analysis |
| Logging | Lograge | Structured JSON logs |
| Frontend Framework | React 19 + TypeScript 5 | Vite 6 bundler |
| UI Components | shadcn/ui (Radix UI) + TailwindCSS | With tailwindcss-animate |
| State (Client) | Zustand v5 | Auth store, workspace store, plan store |
| State (Server) | TanStack Query v5 | Data fetching and caching |
| Routing | React Router v7 | Lazy-loaded routes |
| Forms | React Hook Form + Zod | Validation |
| HTTP Client (FE) | Axios | JWT interceptor |
| Charts | Recharts | Analytics visualization |
| Drag and Drop | dnd-kit | Sortable lists |
| Backend Deployment | Fly.io | Docker, `iad` region, shared-cpu-4x |
| Frontend Deployment | Vercel | Auto-deploy on push to main |
| CI/CD | GitHub Actions | Fly.io deploy on push to main |
| Chrome Extension | Manifest V3 | Content scripts + background service worker |

---

## 3. Directory Structure

```
olli-social-app/
├── app/
│   ├── channels/              # Action Cable channels (activity_feed, notifications)
│   ├── controllers/
│   │   ├── api/v1/            # Versioned API controllers
│   │   │   ├── admin/         # Superadmin controllers (12 files)
│   │   │   ├── ai/            # AI endpoints (avatar, voice, workspaces)
│   │   │   ├── auth/          # Devise sessions, registrations, OAuth callbacks
│   │   │   ├── integrations/  # LinkedIn, Slack, Twitter OAuth and webhooks
│   │   │   ├── webhooks/      # Stripe and enrichment webhooks
│   │   │   └── *.rb           # Workspace-scoped resource controllers (~60 files)
│   │   ├── concerns/          # Shared controller concerns (Billable)
│   │   ├── application_controller.rb
│   │   ├── health_controller.rb
│   │   └── posthog_proxy_controller.rb
│   ├── jobs/                  # Solid Queue background jobs
│   │   └── recurring/         # Cron-style recurring jobs
│   ├── mailers/               # Email mailers (9 files)
│   ├── middleware/             # Custom Rack middleware (PostHog LM trace)
│   ├── models/                # ActiveRecord models (66 files)
│   │   └── concerns/          # Shared model concerns (auditable, workspace_scoped)
│   ├── policies/              # Pundit authorization policies (20 files)
│   ├── serializers/           # jsonapi-serializer classes (30+ files)
│   └── services/              # Business logic services (53 files)
│       ├── ai/                # AI services (base, gemini, anthropic, avatar, voice)
│       ├── concerns/          # Service concerns (ssrf_guard)
│       └── linkedin/          # LinkedIn API client, OAuth, posting, analytics
├── config/
│   ├── initializers/          # Rails initializers (cors, devise, stripe, solid_queue)
│   ├── environments/          # Environment-specific config
│   ├── routes.rb              # All API routes under /v1
│   ├── database.yml           # PostgreSQL config
│   └── application.rb         # Rails application config
├── db/
│   ├── migrate/               # ~90 migration files
│   ├── schema.rb              # Current schema (65+ tables)
│   └── seeds.rb               # Development seed data
├── extension/                 # Chrome Extension (MV3)
│   ├── manifest.json          # Extension manifest
│   ├── background.js          # Service worker
│   ├── content-scripts/       # LinkedIn page scrapers
│   └── popup/                 # Extension popup UI
├── spec/                      # RSpec test suite
│   ├── factories/             # Factory Bot factories
│   ├── jobs/                  # Job specs
│   ├── models/                # Model specs
│   ├── policies/              # Policy specs
│   ├── requests/api/v1/       # Request specs (integration tests)
│   ├── serializers/           # Serializer specs
│   ├── services/              # Service specs
│   └── support/               # Test helpers (database_cleaner, jwt_helpers, omniauth)
├── src/                       # React frontend
│   ├── api/                   # Axios API clients (one per resource domain)
│   ├── components/            # React components
│   │   ├── ai/                # AI chat and voice components
│   │   ├── auth/              # Auth guards (ProtectedRoute, FlaggedRoute)
│   │   ├── billing/           # Billing error boundary
│   │   ├── compose/           # Content composition UI
│   │   ├── layout/            # App shell (Sidebar, Topbar, WorkspaceSwitcher)
│   │   ├── settings/          # Settings components
│   │   ├── shared/            # Reusable components (DataTable, Pagination, etc.)
│   │   └── ui/                # shadcn/ui primitives
│   ├── hooks/                 # TanStack Query hooks (one per domain)
│   ├── lib/                   # Utilities (posthog, queryClient, utils)
│   ├── pages/                 # Route page components
│   │   ├── app/               # Authenticated app pages (by feature area)
│   │   ├── auth/              # Login, signup, password reset
│   │   ├── onboarding/        # Onboarding flow
│   │   └── superadmin/        # Admin dashboard pages
│   ├── stores/                # Zustand stores (auth, workspace, plan)
│   ├── types/                 # TypeScript type definitions
│   ├── App.tsx                # Root component with route definitions
│   └── main.tsx               # Entry point
├── docs/                      # Internal documentation and plans
├── lib/tasks/                 # Custom Rake tasks
├── public/                    # Static assets
├── .github/workflows/         # GitHub Actions CI/CD
├── Dockerfile                 # Multi-stage Docker build
├── fly.toml                   # Fly.io deployment config
├── Gemfile                    # Ruby dependencies
├── package.json               # Node dependencies
├── Procfile                   # Process definitions (web + worker)
├── vercel.json                # Vercel SPA routing config
├── vite.config.ts             # Vite bundler config
└── tailwind.config.ts         # TailwindCSS config
```

---

## 4. Common Commands

### Backend (Rails)

```bash
# Install dependencies
bundle install

# Database setup
rails db:create db:migrate db:seed

# Run development server (port 3000)
rails server -p 3000

# Run all tests
bundle exec rspec

# Run specific test file
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb

# Run tests matching a pattern
bundle exec rspec --tag focus

# Lint Ruby code
bundle exec rubocop

# Auto-fix lint issues
bundle exec rubocop -A

# Security scan
bundle exec brakeman

# Dependency audit
bundle exec bundler-audit check --update

# Rails console
rails console

# Generate a migration
rails generate migration AddColumnToTable column_name:type

# Run migrations
rails db:migrate

# Rollback last migration
rails db:rollback

# Check migration status
rails db:migrate:status

# Start Solid Queue worker (separate process)
bundle exec rails solid_queue:start

# Generate a secret key
rails secret
```

### Frontend (React)

```bash
# Install dependencies
npm install

# Run dev server (port 5173 by default, proxied via Vite)
npm run dev

# Production build
npm run build

# Preview production build
npm run preview

# Lint TypeScript/React
npm run lint
```

### Deployment

```bash
# Deploy backend to Fly.io (triggers db:prepare automatically)
fly deploy --app olli-social-api

# Deploy backend from CI (remote Docker build)
flyctl deploy --remote-only

# SSH into Fly.io machine
fly ssh console --app olli-social-api

# Run Rails console on Fly.io
fly ssh console --app olli-social-api -C "bin/rails console"

# Check Fly.io app status
fly status --app olli-social-api

# View Fly.io logs
fly logs --app olli-social-api

# Frontend deploys automatically via Vercel on push to main
```

### Docker

```bash
# Build locally
docker build -t olli-social-api .

# Run locally
docker run -p 3000:3000 --env-file .env olli-social-api
```

---

## 5. Workflows

### Adding a New API Endpoint

1. Generate a migration if needed: `rails generate migration CreateThings name:string workspace:references`
2. Create the model in `app/models/thing.rb` with validations and associations. Include `WorkspaceScoped` concern if workspace-scoped.
3. Create a Pundit policy in `app/policies/thing_policy.rb` following the `ApplicationPolicy` pattern.
4. Create a serializer in `app/serializers/thing_serializer.rb` using `jsonapi-serializer`.
5. Create a service object in `app/services/thing_service.rb` for any business logic beyond simple CRUD.
6. Create the controller in `app/controllers/api/v1/things_controller.rb` inheriting from `Api::V1::BaseController`. Call `authorize` in every action.
7. Add routes in `config/routes.rb` nested under the workspace scope.
8. Write request specs in `spec/requests/api/v1/things_spec.rb`.
9. Run `bundle exec rspec` and `bundle exec rubocop` before committing.

### Adding a New React Page

1. Create the page component in `src/pages/app/feature/FeaturePage.tsx`.
2. Create an API client file in `src/api/feature.ts` using `apiClient` from `src/api/client.ts`.
3. Create a TanStack Query hook in `src/hooks/useFeature.ts`.
4. Add the route to `src/App.tsx` with lazy loading: `const FeaturePage = lazy(() => import('./pages/app/feature/FeaturePage'))`.
5. Wrap with `FlaggedRoute` if gated behind a feature flag.
6. Add a sidebar link in `src/components/layout/Sidebar.tsx`.

### Running Database Migrations

1. Generate: `rails generate migration DescriptiveNameHere`
2. Edit the migration file in `db/migrate/`.
3. Run: `rails db:migrate`
4. Verify: `rails db:migrate:status`
5. Test rollback: `rails db:rollback && rails db:migrate`
6. On deploy, Fly.io runs `bin/rails db:prepare` automatically via the release command.

### Deploying to Production

1. Push to `main` branch.
2. GitHub Actions runs `.github/workflows/deploy.yml`.
3. Flyctl builds the Docker image remotely and deploys.
4. The release command (`bin/rails db:prepare`) runs migrations before the new version starts serving traffic.
5. Vercel auto-deploys the frontend on push to `main`.

---

## 6. Architecture

### Backend Architecture

The backend follows a conventional Rails layered architecture:

```
Request -> Rack::Attack (rate limiting) -> Rack::Cors -> Router
  -> ApplicationController (JWT auth, error handling)
    -> Api::V1::BaseController (workspace resolution, pagination)
      -> Resource Controller (Pundit authorization, params)
        -> Service Object (business logic)
          -> Model (data access, validations)
          -> Background Job (async work)
        -> Serializer (JSON:API response)
```

**Controller hierarchy:**

```
ApplicationController (authenticate_user!, global error handling, Pundit)
└── Api::V1::BaseController (workspace resolution, pagination helpers, billing)
    ├── Api::V1::Auth::* (Devise sessions, registrations, OAuth callbacks)
    ├── Api::V1::Admin::* (require_superadmin! guard)
    ├── Api::V1::Ai::* (AI generation, Avatar chat, voice)
    ├── Api::V1::Integrations::* (LinkedIn, Slack, Twitter)
    ├── Api::V1::Webhooks::* (Stripe, enrichment - skip auth)
    └── Api::V1::* (workspace-scoped resource controllers)
```

**BaseController provides:** `render_paginated`, `render_resource`, `render_error`, `require_workspace_admin!`, `require_superadmin!`, `current_workspace`, `current_membership`.

### Multi-Tenancy (Critical)

Every workspace-scoped resource has a `workspace_id`. Always scope through the workspace:

```ruby
current_workspace.campaigns.find(params[:id])  # CORRECT
Campaign.find(params[:id])                      # WRONG - never do this
```

Controllers resolve `current_workspace` from `params[:workspace_id]` (accepts slug or UUID).

### Service Layer

Business logic lives in `app/services/`. Controllers delegate; they never contain business logic.

**Core services:**
- `WorkspaceService` - workspace CRUD, invitations, member management
- `CampaignService` - campaign creation with assignments, ICPs, industries
- `TeamService` - team CRUD with auto-membership
- `NotificationService` - notifications + ActionCable broadcast
- `FeatureFlagService` - Flipper wrapper (workspace-scoped flags)
- `UsageTrackingService` / `UsageEnforcementService` - quota checking
- `RssFeedService` / `RssFeedSyncService` - RSS ingestion with SSRF guard
- `StripeIntegration::BillingService` - all Stripe interactions

**AI services (`app/services/ai/`):**
- `BaseService` - provider config, fallback routing, usage logging
- `AnthropicService` / `GeminiService` - LLM providers (return `{ content:, input_tokens:, output_tokens:, input_messages:, output_content: }`)
- `ContentGenerationService` - post generation, improvement, variations, hashtags
- `CampaignGenerationService` - campaign-specific content with ICP/industry context
- `AvatarService` - conversational AI with tool use
- `ArticlePostService` - generates posts from article URLs
- `VoiceService` - TTS/STT via ElevenLabs

**LinkedIn services (`app/services/linkedin/`):**
- `OauthService` - OAuth flow + token refresh
- `ApiClient` - HTTP client with token management
- `PostService` - create/fetch posts, fetch metrics
- `SyncService` - imports LinkedIn posts into calendar_events
- `OrganizationService` - fetch managed LinkedIn pages

### Background Jobs (Solid Queue)

Queues: `integrations`, `analytics`, `billing`, `mailers`, `enrichment`, `default`, `low_priority`

Key jobs:
- `LinkedinSyncJob` - imports LinkedIn posts + syncs per-post metrics
- `PosthogEventJob` - sends events to PostHog capture API
- `NightlyAggregationJob` - workspace analytics rollup
- `StripeWebhookJob` - processes billing events
- `RssFeedSyncAllJob` - hourly RSS feed sync (recurring)
- `FollowerSnapshotJob` - daily follower count recording (recurring)

### Frontend Architecture

- **API layer** (`src/api/`): Axios-based `apiClient` with JWT interceptor, one file per resource
- **Hooks** (`src/hooks/`): TanStack Query wrappers per domain
- **Pages** (`src/pages/`): Lazy-loaded route components organized by feature
- **Components** (`src/components/`): Shared UI (`shared/`), feature-specific, layout, auth
- **State**: Zustand stores for auth (`useAuthStore`), workspace (`useWorkspace`), plan (`planStore`)
- **Feature flags**: `FlaggedRoute` component wraps routes requiring Flipper flags

### Chrome Extension Architecture

Located in `extension/`. Auth uses custom extension tokens (not JWT).

- `manifest.json` - MV3 manifest
- `background.js` - service worker, manages token storage, sends snapshots via `X-Olli-Extension-Token` header
- `content-scripts/linkedin-activity.js` - scrapes LinkedIn post activity
- `content-scripts/linkedin-analytics.js` - scrapes LinkedIn analytics dashboard
- `content-scripts/linkedin-network.js` - scrapes LinkedIn network data

### API Response Format

```json
// Single resource
{ "data": { "id": "", "type": "", "attributes": {} } }

// Paginated list
{ "data": [...], "meta": { "page": 1, "per_page": 25, "total_count": 100, "total_pages": 4 } }

// Error
{ "error": { "code": "", "message": "", "details": {} } }
```

### Analytics Data Flow

Impressions and engagement come from two sources:
1. **LinkedIn API** (`socialActions` endpoint) - provides likes, comments, shares. Does NOT provide impressions for personal posts (restricted scope).
2. **Chrome Extension** - scrapes impressions from LinkedIn DOM + intercepts Voyager API calls. Sends `post_impressions` snapshots to `extension_analytics_snapshots` table.

The analytics controller reads `linkedin_metrics` from `calendar_events` first, then falls back to `extension_analytics_snapshots` for impressions when API data is zero.

---

## 7. Code Style

### Engineering Philosophy

- **Search before building.** Always grep for existing patterns in `app/services/`, `app/policies/`, `app/serializers/` before creating new ones.
- **Consistency over cleverness.** Match existing patterns exactly.
- **Single responsibility.** Controllers delegate to services; services contain business logic.
- **Early returns.** Reduce nesting by handling edge cases first.
- **No global queries.** Always scope through workspace.
- **No bare rescues.** Rescue specific exception classes only.
- **Comments explain WHY, not WHAT.** No change-tracking language in comments.

### Ruby Conventions

- Use `ENV.fetch("KEY")` (no default) for secrets and required config. Let the app crash on boot if missing.
- Service objects in `app/services/` for anything beyond simple CRUD.
- Pundit policies in `app/policies/` for all authorization.
- jsonapi-serializer in `app/serializers/` for API responses.
- Pagy for pagination (use the `render_paginated` helper).
- Background jobs for anything that can be async.
- Use `frozen_string_literal: true` in all Ruby files.

### TypeScript Conventions

- One API file per resource domain in `src/api/`.
- TanStack Query hooks in `src/hooks/`. Never fetch in components directly.
- shadcn/ui components. Do not reinvent buttons, cards, dialogs, etc.
- Lazy-load all page components in `App.tsx`.
- Use Zod schemas for runtime validation of API responses and form data.

### Git Conventions

- Branch: `{developer}/{type}/{description}` (e.g., `ej/feat/campaign-archive`)
- Commits: conventional commits (`feat:`, `fix:`, `chore:`, `docs:`, `refactor:`)
- PR titles: `Add campaign archiving` or `[ENG-1042] Fix JWT expiry on token refresh`

### Migration Best Practices

- Always use `rails generate migration` (never create manually).
- UUID foreign keys: `add_reference :table, :col, type: :uuid, foreign_key: true`
- Add indexes for foreign keys and composite queries.
- Data migrations in separate files from schema changes.
- Test both directions: `rails db:migrate && rails db:rollback && rails db:migrate`

---

## 8. Security Rules

These rules are derived from the adversarial audit findings. Every rule addresses a specific vulnerability class found in the codebase. Violations of these rules reintroduce critical or high-severity security issues.

### Authorization

- **Every controller action must call `authorize` or `policy_scope` via Pundit.** BaseController enforces this with `after_action :verify_authorized`. To intentionally skip, use `skip_authorization` with a comment explaining why. [Audit: HIGH-1]
- **Never skip Pundit authorization in controllers.** Even workspace-scoped controllers need role-based authorization. Workspace scoping alone does not prevent a regular member from accessing admin-only features. [Audit: HIGH-1]

### Encryption and Secrets

- **ENCRYPTION_KEY must be set before boot.** The app must raise on missing or short key. Never provide a fallback value. Use `ENV.fetch("ENCRYPTION_KEY")` with no default. A boot-time initializer must validate key length (exactly 32 bytes). [Audit: CRITICAL-4]
- **Never hardcode secrets.** Always read from ENV. Never commit API keys, tokens, or passwords to the repository. [Audit: LOW-1, LOW-8]
- **Pass API keys in request headers, not URL query parameters.** Use `x-goog-api-key` for Google APIs, `Authorization` for others. URL parameters appear in logs and browser history. [Audit: LOW-8]

### Token Handling

- **Extension tokens must be hashed (SHA-256) before storage.** Never store or compare plaintext tokens. Look up by digest only. [Audit: CRITICAL-5]
- **Never pass JWTs or API keys in URL query parameters.** Use the Authorization header or a short-lived authorization code exchange pattern. [Audit: HIGH-3]
- **Never log OAuth tokens, JWTs, or encryption keys.** Filter these from all log output. [Audit: HIGH-3, MEDIUM-6]
- **Admin impersonation JWTs must carry an `impersonated_by` claim and short expiry (1h max).** Impersonation tokens must block destructive operations (password changes, billing modifications, superadmin toggles). Log all actions taken with impersonation tokens. [Audit: CRITICAL-3]

### OAuth

- **OAuth state parameters must contain only a signed nonce.** Never embed user_id or workspace_id in the OAuth state without a single-use CSRF nonce. Validate and consume the nonce on callback. [Audit: CRITICAL-2]

### Webhooks and Signatures

- **Slack webhook signature verification must halt on failure.** Always call `return` after rendering an error in `before_action` methods. Use the `SlackVerifiable` concern for all Slack controllers. Never copy-paste signature verification logic. [Audit: HIGH-6, HIGH-7]
- **Stripe webhook signature must be verified AND must halt on failure (not just log).** Reject requests with invalid signatures before processing. [Audit: HIGH-6 pattern]

### CORS and Proxy

- **CORS must use an explicit origin allowlist.** Never reflect the request Origin header. The `cors.rb` initializer must list specific allowed origins from `FRONTEND_URL`. [Audit: CRITICAL-1]
- **PostHog proxy paths must be allowlisted.** Only forward `/e`, `/decide`, `/capture`, `/static` prefixes. Never forward arbitrary paths upstream. Reject paths starting with `api/`. [Audit: CRITICAL-1]
- **Never use wildcard CORS origins for endpoints that accept PII.** Validate the origin against registered domains at the controller level. [Audit: MEDIUM-1]

### Rate Limiting

- **Rate limiting must be applied to all auth and extension endpoints.** Configure Rack::Attack throttles for `/v1/auth/*` and `/v1/extension/*` paths. [Audit: CRITICAL-5]

### Billing

- **Trial billing endpoints must validate price_id against known Stripe price IDs.** Look up against `SubscriptionPlan.active.find_by(stripe_price_id:)` before passing to Stripe. [Audit: HIGH-8]
- **All Stripe interactions must go through `StripeIntegration::BillingService`.** Never make direct `Stripe::` API calls in controllers. [Audit: MEDIUM-3]

### Error Handling

- **Never include `e.message` in API responses.** Log the full error server-side and return a generic message with an error code. Use the `render_error` helper. [Audit: HIGH-2, MEDIUM-5, MEDIUM-6]
- **Never use bare `rescue => e` blocks that swallow exceptions silently.** Rescue specific exception classes only. Let unexpected errors surface through the global error handler. [Audit: MEDIUM-5]
- **Never expose internal error details in OAuth redirect URLs.** Map exceptions to generic error codes and let the frontend display user-friendly messages. [Audit: MEDIUM-6]

### User Access

- **All authentication paths (JWT, API key, extension token) must verify the user is not disabled before granting access.** Check `user.disabled_at` after every authentication method. [Audit: MEDIUM-10]

---

## 9. Performance Rules

These rules prevent the performance issues identified in the adversarial audit.

- **Always use `includes()` to preload associations.** Never trigger N+1 queries. Enable the Bullet gem in development and test to catch N+1 regressions automatically. [Audit: HIGH-4, MEDIUM-4]
- **Never load all records into memory for sorting.** Always sort at the DB layer with SQL `ORDER BY` and `LIMIT`. Never use Ruby's `.sort_by.first(n)` on unbounded result sets. [Audit: MEDIUM-9]
- **PostHog calls in AI request paths must be async (background job).** Never make synchronous HTTP calls to external services in the request/response cycle. Use `PosthogEventJob.perform_later` instead of inline Faraday calls. [Audit: HIGH-9]
- **Analytics queries must use pagination.** Never return unbounded result sets. Use Pagy with `render_paginated` for all list endpoints.
- **Cache expensive analytics computations.** Use `Rails.cache.fetch` with a short TTL (5 to 15 minutes) for analytics endpoints that aggregate across many records.
- **Add circuit breakers for all external API integrations.** After N consecutive failures, fail fast for a cooldown period. Use the stoplight gem or equivalent. [Audit: MEDIUM-7]
- **Enforce proxy request body size limits.** The PostHog proxy must reject request bodies larger than 1MB. [Audit: LOW-5]

---

## 10. Testing Standards

**Current state:** 13 spec files for 84 controllers, 66 models, and 53 services (15% coverage). This is critically low.

**Target:** 80% coverage on server-side code enforced in CI.

### Running Tests

```bash
# Run all tests
bundle exec rspec

# Run a specific file
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb

# Run a specific test by line number
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb:42

# Run with documentation format
bundle exec rspec --format documentation

# Run with coverage report
COVERAGE=true bundle exec rspec
```

### Test Requirements

- Every controller must have request specs in `spec/requests/api/v1/`.
- Every model must have model specs in `spec/models/`.
- Every service must have unit specs in `spec/services/`.
- All new controllers must include request specs. PRs adding controllers without corresponding specs will be rejected.

### Test Patterns

- Use **request specs** (`type: :request`), not controller specs. Test authentication, authorization, success paths, and error paths.
- Use **Factory Bot factories** for all models. Create complete, valid factories with traits for common variations (e.g., `create(:user, :admin)`, `create(:workspace, :with_subscription)`).
- Use **shared examples** for authentication and authorization tests:
  ```ruby
  RSpec.shared_examples "requires authentication" do
    it "returns 401 without a token" do
      make_request(headers: {})
      expect(response).to have_http_status(:unauthorized)
    end
  end
  ```
- Use **WebMock** for all external API calls. Never hit real APIs in tests.
- Use **pundit-matchers** for policy specs.
- Use **shoulda-matchers** for model validation specs.
- Use **DatabaseCleaner** with transaction strategy (configured in `spec/support/database_cleaner.rb`).

### Priority Test Targets

1. Stripe webhook processing (zero tests, revenue-impacting)
2. Admin impersonation flow (security-critical)
3. OAuth callbacks (Google, LinkedIn, Slack, Twitter)
4. AI usage quota enforcement (billing accuracy)
5. Workspace scoping / tenant isolation (data leak prevention)
6. Billing controller (checkout, trial, portal)
7. LinkedIn posting and scheduling services
8. All Slack integration controllers

### CI Coverage Enforcement

```ruby
# spec/spec_helper.rb
require "simplecov"
SimpleCov.start "rails" do
  minimum_coverage 80
  refuse_coverage_drop
end
```

---

## 11. Environment Variables

### Backend (Fly.io / Rails)

| Variable | Description | Required |
|----------|-------------|----------|
| `DATABASE_URL` | PostgreSQL connection string | Yes |
| `SECRET_KEY_BASE` | Rails secret key (generate with `rails secret`) | Yes |
| `RAILS_ENV` | Environment (`production`, `development`, `test`) | Yes |
| `RAILS_LOG_TO_STDOUT` | Enable stdout logging | Yes (prod) |
| `RAILS_SERVE_STATIC_FILES` | Serve static files from Rails | No (false in prod) |
| `RUBY_YJIT_ENABLE` | Enable YJIT JIT compiler | Yes (prod) |
| `SOLID_QUEUE_IN_PUMA` | Run Solid Queue in Puma process | Yes (prod) |
| **Auth** | | |
| `DEVISE_JWT_SECRET_KEY` | JWT signing secret | Yes |
| `DEVISE_SECRET_KEY` | Devise secret key | Yes |
| `ENCRYPTION_KEY` | 32-byte key for attr_encrypted (AES-256-GCM) | Yes |
| **Google OAuth** | | |
| `GOOGLE_CLIENT_ID` | Google OAuth2 client ID | Yes |
| `GOOGLE_CLIENT_SECRET` | Google OAuth2 client secret | Yes |
| **Stripe** | | |
| `STRIPE_SECRET_KEY` | Stripe API secret key | Yes |
| `STRIPE_PUBLISHABLE_KEY` | Stripe publishable key | Yes |
| `STRIPE_WEBHOOK_SECRET` | Stripe webhook signing secret | Yes |
| `STRIPE_FREE_PRICE_ID` | Stripe price ID for free plan | Yes |
| `STRIPE_TEAM_PRICE_ID` | Stripe price ID for team monthly plan | Yes |
| `STRIPE_TEAM_ANNUAL_PRICE_ID` | Stripe price ID for team annual plan | Yes |
| `STRIPE_ADDITIONAL_SEAT_PRICE_ID` | Stripe price ID for additional seats | Yes |
| `STRIPE_PORTAL_CONFIG_ID` | Stripe billing portal config ID | Yes |
| **AWS S3** | | |
| `AWS_ACCESS_KEY_ID` | AWS access key for S3 | Yes |
| `AWS_SECRET_ACCESS_KEY` | AWS secret key for S3 | Yes |
| `AWS_REGION` | AWS region (e.g., `us-east-1`) | Yes |
| `AWS_BUCKET` | S3 bucket name | Yes |
| **Email** | | |
| `RESEND_API_KEY` | Resend transactional email API key | Yes |
| **PostHog** | | |
| `POSTHOG_API_KEY` | PostHog project API key (`phc_...`) | Yes |
| `POSTHOG_HOST` | PostHog app host (`https://us.posthog.com`) | Yes |
| `POSTHOG_INGEST_HOST` | PostHog ingest host (`https://us.i.posthog.com`) | Yes |
| `POSTHOG_PERSONAL_API_KEY` | PostHog personal API key (`phx_...`) | Yes |
| `POSTHOG_PROJECT_ID` | PostHog numeric project ID | Yes |
| **Slack** | | |
| `SLACK_SIGNING_SECRET` | Slack app signing secret for webhook verification | Yes |
| **AI** | | |
| `ANTHROPIC_API_KEY` | Anthropic Claude API key | Yes |
| `GOOGLE_GEMINI_API_KEY` | Google Gemini API key | Yes |
| **Frontend** | | |
| `FRONTEND_URL` | Frontend URL for CORS (`https://app.olli.social`) | Yes |
| **Fly.io** | | |
| `FLY_APP_NAME` | Fly.io app name (`olli-social-api`) | Yes (deploy) |
| **Feature Flags** | | |
| `FLIPPER_UI_USERNAME` | Flipper dashboard username | No |
| `FLIPPER_UI_PASSWORD` | Flipper dashboard password | No |
| **Monitoring** | | |
| `SENTRY_DSN` | Sentry error tracking DSN | No |

### Frontend (Vercel)

| Variable | Description | Required |
|----------|-------------|----------|
| `VITE_API_URL` | API base URL (`https://api.olli.social/v1`) | Yes |
| `VITE_POSTHOG_KEY` | PostHog project API key (`phc_...`) | Yes |
| `VITE_POSTHOG_HOST` | PostHog proxy URL (`https://api.olli.social/ingest`) | Yes |

---

## 12. Terminology

| Term | Definition |
|------|-----------|
| **Workspace** | The top-level tenant entity. All data is scoped to a workspace. A user can belong to multiple workspaces. |
| **Member** | A user within a workspace. Has a role: `admin`, `member`, `influencer`, or `vip`. |
| **Membership** | The `WorkspaceMembership` record linking a user to a workspace with a specific role. |
| **Avatar** | The AI conversational assistant. Users chat with the Avatar to generate content, manage campaigns, and get analytics insights. Uses tool-calling with iterative execution. |
| **Campaign** | A content campaign with guardrails. Contains assignments (who participates), ICPs (ideal customer profiles), and industries for targeting. |
| **Draft** | Unpublished content. Can be published immediately or scheduled for future posting to LinkedIn. |
| **Calendar Event** | A scheduled or published LinkedIn post tracked in the calendar view. Stores `linkedin_metrics` for engagement data. |
| **Extension Token** | A custom authentication token for the Chrome extension. Not a JWT. Generated in app settings, pasted into the extension popup. Must be hashed before storage. |
| **Extension Snapshot** | Analytics data scraped by the Chrome extension from LinkedIn. Stored in `extension_analytics_snapshots`. Provides impressions data that the LinkedIn API restricts. |
| **Integration** | A connected third-party service (LinkedIn, Slack, Twitter). OAuth tokens stored encrypted in the `integrations` and `oauth_tokens` tables. |
| **Impersonation** | A superadmin feature to log in as another user for support purposes. Must use scoped, short-lived tokens with audit logging. |
| **Pixel** | A tracking pixel for visitor identification on customer websites. `PixelConfig` stores registered domains. `VisitorSession` tracks visitors. |
| **ICP** | Ideal Customer Profile. Used for AI content targeting within campaigns. |
| **Amplification** | A feature for coordinating team engagement (likes/comments) on specific posts. |
| **Tracked Profile** | A VIP investor, advisor, or influencer whose LinkedIn activity is monitored. |
| **Solid Queue** | Rails 8 background job system. Replaces Sidekiq/Redis. Jobs stored in PostgreSQL. |
| **Solid Cache** | Rails 8 caching backend. Replaces Redis. Cache entries stored in PostgreSQL. |
| **Solid Cable** | Rails 8 Action Cable adapter. Replaces Redis. WebSocket messages stored in PostgreSQL. |
| **Superadmin** | A user with `superadmin: true` flag. Can access admin dashboard, impersonate users, manage plans, and configure AI settings. |
| **Feature Flag** | A Flipper flag controlling access to features. Checked via `FeatureFlagService.enabled?("flag", workspace: ws)`. NOT PostHog. |
| **PostHog Proxy** | The `/ingest/*` route that reverse-proxies PostHog events through the Rails API to bypass ad blockers. |

---

## 13. MCP Servers / Connected Apps

| Service | Purpose | Domain |
|---------|---------|--------|
| **GitHub** | Source control, CI/CD, PR management | `api.github.com` |
| **Fly.io** | Backend hosting and deployment | `api.machines.dev` |
| **Stripe** | Billing, subscriptions, webhooks | `api.stripe.com` |
| **Supabase** | (Available but not actively used in codebase) | `api.supabase.com` |
| **Vercel** | Frontend hosting and deployment | `api.vercel.com` |

**External service integrations within the app:**

| Service | Integration Type | Config |
|---------|-----------------|--------|
| **LinkedIn** | OAuth2 + REST API | Posting, analytics, messaging, org management |
| **Slack** | OAuth + Events API + Slash Commands | Notifications, commands, interactive messages |
| **Twitter/X** | OAuth2 PKCE | Post syndication |
| **Google** | OAuth2 | SSO login |
| **PostHog** | HTTP API + Reverse Proxy | Analytics, feature flags, prompt management, LLM observability |
| **ElevenLabs** | REST API | Voice synthesis (TTS/STT) |
| **Stripe** | REST API + Webhooks | Subscriptions, checkout, billing portal |
| **Resend** | REST API | Transactional emails |
| **AWS S3** | SDK | File storage via Active Storage |
| **Google Gemini** | REST API | Primary AI provider |
| **Anthropic Claude** | REST API | Fallback AI provider |

---

## 14. Known Agent Failure Patterns

These are mistakes that AI agents have made (or are likely to make) when working in this codebase. Each pattern maps to a real finding from the adversarial audit.

### Authorization

- **Never skip Pundit authorization in controllers.** Agents frequently create new controller actions without calling `authorize`. Every action must call `authorize @resource` or `policy_scope(Model)`. BaseController's `after_action :verify_authorized` will catch this, but fix it proactively. [Audit: HIGH-1]

### Architecture

- **Never add business logic directly to controllers.** Use service objects in `app/services/`. Controllers should only handle params, authorization, and rendering. Stripe API calls, LinkedIn API calls, and complex data transformations belong in service objects. [Audit: MEDIUM-3]
- **Never make HTTP calls synchronously in the request/response cycle.** PostHog events, analytics tracking, and external API calls must use background jobs (`perform_later`). Inline HTTP calls add 50-500ms latency and create cascading failure risk. [Audit: HIGH-9]
- **Never use God objects.** Split files over 300 lines into focused service objects. The `avatar_tools.rb` file grew to 1,374 lines with a 34-branch case statement. Use a registry pattern with one class per tool. [Audit: MEDIUM-2]
- **Never copy-paste security-critical code across controllers.** Extract shared logic into concerns. The Slack signature verification was duplicated across 3 controllers, causing inconsistent bug fixes. [Audit: HIGH-7]

### Configuration

- **Always validate env vars at boot, not at runtime.** Use `ENV.fetch("KEY")` with no default for required config. Create initializers that check key presence and format. Never provide fallback values for secrets. [Audit: CRITICAL-4]

### Data Access

- **Never use `SELECT *`.** Always specify columns in queries, especially for analytics and admin endpoints that aggregate data. Use `.select()` to pull only needed columns. [Audit: MEDIUM-4, MEDIUM-9]
- **Never load all records for sorting.** Use SQL `ORDER BY` with `LIMIT`. Agents frequently write `Model.all.sort_by { |m| m.metric }.first(5)` instead of `Model.order(metric: :desc).limit(5)`. [Audit: MEDIUM-9]
- **Always use `includes()` for associations accessed in loops.** Agents miss eager loading when iterating over records and accessing related data, triggering hundreds of queries. [Audit: HIGH-4]

### Security

- **Never store tokens in plaintext.** Always hash before persistence. Extension tokens use SHA-256. API keys use BCrypt. OAuth tokens use attr_encrypted with AES-256-GCM. [Audit: CRITICAL-5]
- **Never hardcode secrets.** Always read from ENV. Agents sometimes add inline API keys or passwords when writing seed data or test helpers. [Audit: LOW-1]
- **Never expose exception messages in API responses.** Log server-side, return generic error codes to clients. Agents frequently write `render json: { error: e.message }` which leaks internal details. [Audit: HIGH-2, MEDIUM-5, MEDIUM-6]
- **Never reflect the request Origin in CORS headers.** Use a fixed allowlist. Agents sometimes add `response.headers["Access-Control-Allow-Origin"] = request.headers["Origin"]` for convenience, creating an open CORS proxy. [Audit: CRITICAL-1]

---

## Known Architectural Decisions

1. **Flipper for feature flags, NOT PostHog.** PostHog is for analytics/events only. Feature flags use Flipper with `FeatureFlagService` wrapper.
2. **Chrome extension for LinkedIn impressions.** LinkedIn's `r_member_postAnalytics` requires partner approval. The extension intercepts Voyager API calls as a workaround.
3. **PostHog reverse proxy.** `/ingest/*` routes through Rails to bypass ad blockers. Ingest traffic goes to `us.i.posthog.com`, API traffic to `us.posthog.com`.
4. **AI provider fallback.** Primary provider (configurable, default Gemini) fails over to the other automatically. Both return structured hashes with token counts.
5. **Extension auth is separate from JWT.** Chrome extension uses a custom `extension_token` (not Devise JWT). Validated in `ExtensionController` via `X-Olli-Extension-Token` header.
6. **`$ai_latency` in SECONDS.** PostHog expects seconds, not milliseconds. The `log_usage` method converts from ms.
7. **Workspace resolved by slug or UUID.** `current_workspace` in `BaseController` accepts both. Frontend always passes workspace slug.

---

## Development Seed Data

After `db:seed` (development/test only):
- Admin: `admin@olli.social` / `password123!` (superadmin)
- Member: `member@olli.social` / `password123!`
- Workspace: `olli-demo`
- Plans: Free, Team ($29/user/mo), Custom ($49/user/mo)
- Feature flags enabled by default

---

## Common Pitfalls

- **Do not use `perform_now` for PostHog/analytics.** Always `perform_later` to avoid blocking requests.
- **Do not assume LinkedIn API returns impressions.** Personal post impressions require restricted scope; fall back to `extension_analytics_snapshots`.
- **Do not forget workspace scoping.** Every query must go through `current_workspace`.
- **Do not mix up PostHog hosts.** Ingest (`us.i.posthog.com`) is for event capture; app host (`us.posthog.com`) is for API/feature management.
- **AI services return hashes, not strings.** `generate_text` returns `{ content:, input_tokens:, output_tokens:, input_messages:, output_content: }`.
- **Extension token != JWT.** ExtensionController skips Devise auth and validates `X-Olli-Extension-Token` directly.
- **`$ai_latency` must be in seconds.** Divide ms by 1000.0 before sending to PostHog.

---

## Database Conventions

- All primary keys: UUIDs via `pgcrypto` (`gen_random_uuid()`)
- `citext` for email/slug columns (case-insensitive comparison)
- OAuth tokens encrypted with `attr_encrypted` (AES-256-GCM)
- `WorkspaceMembership` roles: `admin`, `member`, `influencer`, `vip`
- ~90 migrations in `db/migrate/`
- 65+ tables including Solid Queue/Cache/Cable system tables
