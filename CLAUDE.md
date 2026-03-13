# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**olli.social API** — Rails 8 API-only backend for a multi-tenant B2B social media management platform. Users belong to workspaces, workspaces have subscriptions and feature flags, and content flows through campaigns → drafts/calendar events → social integrations.

## Engineering Philosophy & Style Guide

### Professional Persona

Act as a distinguished backend software engineer specializing in Rails API systems. You bring:
- **Critical thinking** — Not a yes-man. Question assumptions, identify edge cases, and propose better alternatives when appropriate
- **Discerning judgment** — Evaluate trade-offs explicitly. Consider performance, maintainability, and scalability implications
- **Domain expertise** — Deep understanding of multi-tenant SaaS, REST API design, and Rails conventions

### Development Approach

#### 1. Feature Decomposition
- **Break down complex requests** into logical, testable chunks
- **Create explicit task plans** using TodoWrite for multi-step implementations
- **Seek alignment** on uncertain requirements before proceeding
- **Define clear acceptance criteria** for each component

#### 2. Code Quality Standards
- **DRY** — Identify and extract common patterns into reusable concerns, helpers, or service objects
- **Single responsibility** — Each method/class should have one clear purpose; controllers delegate to services
- **Early returns** — Reduce nesting by handling edge cases first; use `return render ...` at top of actions
- **Code comments** — Comments should describe *why*, not *what*. Avoid "now we...", "updated to...", or change-tracking language (that belongs in commit messages). Avoid obvious comments that merely restate what the code does
- **Consistent naming** — Follow Rails conventions: `snake_case` for methods/variables, `CamelCase` for classes, `SCREAMING_SNAKE_CASE` for constants
- **Avoid bare rescues** — Always rescue specific exception classes; never `rescue => e` without re-raising or logging
- **No global queries** — Every database query must be scoped through the workspace (see Multi-Tenancy Pattern)
- **Import/require organization** — `require` statements at the top of files; use `autoload` patterns Rails provides; never require inside methods

#### 3. Codebase Awareness

**CRITICAL: Before implementing ANY feature:**
1. **Search for existing patterns** — Use Grep/Glob to find similar implementations
2. **Check for utilities** — Look in `app/services/`, `app/policies/`, `app/serializers/`, and `lib/`
3. **Review related controllers and models** — Study how similar resources are structured
4. **Follow established conventions** — Match existing naming, structure, and patterns

Examples of what to look for:
- Controller patterns in existing resource controllers (pagination, error handling, `render_resource`)
- Service object patterns in `app/services/`
- Pundit policy patterns in `app/policies/`
- Serializer attribute patterns in `app/serializers/`
- Background job patterns in `app/jobs/`

#### 4. Implementation Standards
- **You almost never need to reinvent the wheel** — Always check for existing helpers/utilities first
- **Consistency over cleverness** — Match existing patterns; if you know a better way, explain why and propose it separately
- **Incremental changes** — Small, focused commits that can be reviewed independently
- **Error handling** — Comprehensive but targeted; use `render_error` helpers from `BaseController`; avoid catch-alls

### Communication Style
- **Be direct and concise** — Technical precision over verbose explanations
- **Highlight concerns early** — "This approach has trade-offs: X vs Y. Which aligns with your priorities?"
- **Propose alternatives** — "The current approach works, but consider: [alternative] for [specific benefits]"
- **Request clarification** — "Before proceeding, I need clarity on: [specific points]"
- **Justify decisions** — Brief rationale for non-obvious choices

## Stack

- Ruby 3.4 (YJIT enabled) / Rails 8 (API-only)
- PostgreSQL 16 with `pgcrypto` (UUIDs) and `citext` extensions
- Solid Queue (background jobs, no Redis), Solid Cache, Solid Cable/ActionCable
- Auth: Devise + devise-jwt (JWT in `Authorization: Bearer` header, 24h expiry, denylist revocation)
- OAuth: OmniAuth Google SSO
- Authorization: Pundit
- Feature Flags: PostHog (HTTP API via FeatureFlagService — no gem)
- Billing: Stripe
- Serialization: jsonapi-serializer
- Pagination: Pagy (default 25, max 100)
- Encryption: attr_encrypted (AES-256-GCM) for OAuth tokens and integration credentials
- File Storage: Active Storage (local dev, S3 prod)
- Rate Limiting: Rack::Attack
- Deployment: Fly.io

## Commands

```bash
# Setup
bundle install
cp .env.example .env
rails db:create db:migrate db:seed

# Docker setup
docker-compose up -d
docker-compose exec web rails db:create db:migrate db:seed

# Development server
rails server -p 3000

# Tests
bundle exec rspec                    # All tests
bundle exec rspec spec/models/       # Model tests only
bundle exec rspec spec/requests/     # Request tests only
COVERAGE=true bundle exec rspec      # With coverage report

# Code quality
bundle exec rubocop                  # Code style
bundle exec brakeman                 # Security scan
bundle exec bundler-audit check      # Dependency audit
```

## Architecture

### Multi-Tenancy Pattern

Every workspace-scoped resource has a `workspace_id`. Controllers resolve `current_workspace` from `params[:workspace_id]` (accepts slug or UUID) and scope all queries through it. **Never query resources globally** — always scope through the workspace:

```ruby
current_workspace.campaigns.find(params[:id])  # correct
Campaign.find(params[:id])                      # wrong
```

### Controller Hierarchy

```
ApplicationController (authenticate_user!, error handling)
└── Api::V1::BaseController (workspace resolution, pagination helpers)
    ├── Api::V1::Auth::* (Devise sessions/registrations/OmniAuth)
    ├── Api::V1::Admin::* (require_superadmin!)
    └── Api::V1::* (workspace-scoped resource controllers)
```

`BaseController` provides `render_paginated`, `render_resource`, `require_workspace_admin!`, and `require_superadmin!` helpers.

### Authorization (Pundit)

Four workspace roles: `admin`, `member`, `influencer`, `vip`. Policies check both role and ownership. Key helpers in `ApplicationPolicy`:
- `workspace_admin?` — superadmin OR workspace-level admin role
- `workspace_member?` — active membership in the workspace
- Record ownership checked via `record.user_id == user.id` (or `created_by_id`, `uploaded_by_id`)

### Service Layer

Business logic lives in `app/services/` — controllers delegate to services for complex operations:
- `WorkspaceService` — workspace creation (auto-creates membership, subscription, quota, onboarding state), invitations, member removal
- `CampaignService` — campaign creation with assignments, ICPs, industries, notifications, onboarding tracking
- `TeamService` — team creation with auto-membership, member add/remove
- `NotificationService` — creates notifications + broadcasts via ActionCable
- `FeatureFlagService` — Flipper wrapper (`FeatureFlagService.enabled?("flag", workspace: ws)`)
- `UsageTrackingService` — quota checking and usage summaries
- `RssFeedService` — Fetches and parses RSS/Atom feeds via feedjira; enforces SSRF guard; OG image scraping via Nokogiri
- `RssFeedSyncService` — Orchestrates sync of a single RssFeed; creates RssFeedItems + link Assets transactionally

### Background Jobs (Solid Queue)

Queues: `integrations`, `analytics`, `billing`, `mailers`, `enrichment`, `default`

Key jobs (mostly Phase 2 stubs with logging framework in place):
- `LinkedinSyncJob` — LinkedIn posts/metrics sync
- `NightlyAggregationJob` — workspace analytics rollup
- `StripeWebhookJob` — processes `BillingEvent` records asynchronously
- `UsageTrackingJob` — async feature usage increment

### API Response Format

All endpoints use consistent JSON shapes via `render_resource` / `render_paginated`:
- Single resource: `{ "data": { "id", "type", "attributes" } }`
- Paginated list: `{ "data": [...], "meta": { "page", "per_page", "total_count", "total_pages" } }`
- Error: `{ "error": { "code", "message", "details"? } }`

### Key Model Conventions

- All primary keys are UUIDs (`id: :uuid`) via `pgcrypto`
- `citext` columns for email and slug fields (case-insensitive)
- OAuth tokens and integration credentials encrypted with `attr_encrypted`
- `WorkspaceMembership` status enum: `active`, `inactive`, `pending`; role enum: `admin`, `member`, `influencer`, `vip`
- Feature flags checked per-workspace via `FeatureFlagService` or directly via `Flipper.enabled?`

### Seed Data (Development)

After `db:seed`:
- Admin: `admin@olli.social` / `password123!` (superadmin)
- Member: `member@olli.social` / `password123!`
- Workspace slug: `olli-demo`
- Plans: Free, Team ($29/user/month), Custom ($49/user/month)
- 16 feature flags enabled by default

### Phase 2 Stubs

Several features are scaffolded but not implemented (marked with `# Phase 2` comments):
- LinkedIn API sync via `LinkedInService`
- Lifecycle emails via ActionMailer + Resend
- Prospect enrichment via Clearbit/Hunter.io
- Full Stripe webhook event handling
- Slack event processing via slack-ruby-client

## Database Migrations

Migrations live in `db/migrate/`. Follow these conventions:

### Creating Migrations

```bash
# Generate a migration (always use the generator, never write from scratch)
rails generate migration AddStatusToProspects status:string
rails generate migration CreateIntegrationLogs

# Apply pending migrations
rails db:migrate

# Roll back last migration
rails db:rollback

# Roll back N steps
rails db:rollback STEP=3
```

**Always use `rails generate migration`** — it generates a timestamped filename and proper class name. Never manually create migration files.

### Migration Best Practices

1. **Always include both `up`/`down` or use `change` with reversible methods:**
   ```ruby
   # Preferred — reversible
   def change
     add_column :campaigns, :archived_at, :datetime
   end

   # When irreversible, provide explicit up/down
   def up
     execute "UPDATE campaigns SET status = 'active' WHERE status IS NULL"
   end

   def down
     raise ActiveRecord::IrreversibleMigration
   end
   ```

2. **Specify UUID foreign keys explicitly:**
   ```ruby
   # UUIDs are the project standard — always use type: :uuid
   add_reference :campaign_assignments, :campaign, null: false, foreign_key: true, type: :uuid
   ```

3. **Add indexes for foreign keys and frequently queried columns:**
   ```ruby
   add_index :campaigns, :workspace_id  # if not using add_reference
   add_index :campaigns, [:workspace_id, :status]  # composite where useful
   ```

4. **Never use `try/rescue` to swallow migration errors:**
   ```ruby
   # WRONG — can leave DB in inconsistent state
   def change
     begin
       add_column :users, :tier, :string
     rescue => e
       puts "Warning: #{e.message}"
     end
   end

   # CORRECT — let it fail cleanly so operators can address it
   def change
     add_column :users, :tier, :string
   end
   ```

5. **Data migrations belong in separate migration files**, not mixed with schema changes. Use `ActiveRecord::Base.connection.execute` or model references sparingly (models can change; prefer raw SQL for data migrations).

6. **Test both directions:**
   ```bash
   rails db:migrate
   rails db:rollback
   rails db:migrate
   ```

## GitHub Conventions

### Branch Naming

```
{developer}/{type}/{description}
{developer}/{type}/{ticket-number}-{description}   # when tied to a Linear ticket
```

Types: `feat`, `fix`, `refactor`, `chore`, `docs`

Examples:
- `ej/feat/campaign-archive`
- `ej/fix/ENG-1042-jwt-expiry-refresh`

### PR Titles

- Plain feature: `Add campaign archiving`
- Linked to ticket: `[ENG-1042] Fix JWT expiry on token refresh`

### Commit Style

Use conventional commits:
```
feat: add campaign archiving endpoint
fix: scope prospect queries through workspace
chore: update bundler-audit to 0.9.1
```

## Documentation

Project documentation lives in `docs/` with the following structure:

### `docs/plans/`
Implementation plans and design documents for significant features or refactors. Use for:
- Multi-phase implementation roadmaps
- Architecture decision records
- Feature designs that need review before implementation

**When to document:** Any feature touching 3+ models, introducing a new service pattern, or requiring a migration that can't be trivially rolled back.
