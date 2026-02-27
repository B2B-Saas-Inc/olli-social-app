# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**ollie.social API** — Rails 8 API-only backend for a multi-tenant B2B social media management platform. Users belong to workspaces, workspaces have subscriptions and feature flags, and content flows through campaigns → drafts/calendar events → social integrations.

## Stack

- Ruby 3.4 (YJIT enabled) / Rails 8 (API-only)
- PostgreSQL 16 with `pgcrypto` (UUIDs) and `citext` extensions
- Solid Queue (background jobs, no Redis), Solid Cache, Solid Cable/ActionCable
- Auth: Devise + devise-jwt (JWT in `Authorization: Bearer` header, 24h expiry, denylist revocation)
- OAuth: OmniAuth Google SSO
- Authorization: Pundit
- Feature Flags: Flipper with ActiveRecord adapter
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
- Admin: `admin@ollie.social` / `password123!` (superadmin)
- Member: `member@ollie.social` / `password123!`
- Workspace slug: `ollie-demo`
- Plans: Free, Team ($29/user/month), Custom ($49/user/month)
- 16 feature flags enabled by default

### Phase 2 Stubs

Several features are scaffolded but not implemented (marked with `# Phase 2` comments):
- LinkedIn API sync via `LinkedInService`
- Lifecycle emails via ActionMailer + Resend
- Prospect enrichment via Clearbit/Hunter.io
- Full Stripe webhook event handling
- Slack event processing via slack-ruby-client
