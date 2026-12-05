
olli Social - React SPA Frontend
The frontend application for ollisocial.com, a social media management platform for B2B teams.

![CI](https://github.com/ejwhite7/olli-social-app/actions/workflows/ci.yml/badge.svg)

Tech Stack
Vite 6 + React 19 + TypeScript 5
TailwindCSS + shadcn/ui (Radix UI primitives)
TanStack Query v5 (server state)
Zustand v5 (client state)
React Router v7 (routing)
React Hook Form v7 + Zod (forms + validation)
Axios (HTTP client with JWT interceptor)
Recharts (charts)
@dnd-kit (drag and drop)
Getting Started
Prerequisites
Node.js >= 20
npm >= 10
Running Rails API backend at http://localhost:3000
Setup
npm install  
cp .env.example .env  
npm run dev  
The app will be available at http://localhost:3001.

Build for Production
npm run build  
npm run preview  
Project Structure
src/  
  api/          - API client and endpoint functions  
  components/   - Reusable UI components (shadcn/ui, layout, shared)  
  hooks/        - Custom React hooks  
  lib/          - Utilities (cn, date formatting, query client)  
  pages/        - Route pages (auth, app, superadmin)  
  stores/       - Zustand stores (auth, workspace)  
  types/        - TypeScript type definitions  
Environment Variables
Variable	Description	Default
VITE_API_URL	API base URL	http://localhost:3000/api/v1
VITE_APP_URL	Frontend URL	http://localhost:3001
VITE_POSTHOG_KEY	PostHog project key	(optional)
VITE_POSTHOG_HOST	PostHog host	https://app.posthog.com

## Link images in Compose

Adding a public HTTP(S) article URL to the draft imports its Open Graph image (or Twitter card image) as a normal attachment. Remove or replace it before publishing. Existing attachments take priority, and opening an old draft does not re-import removed media. This produces a photo post with the URL in its text, not a clickable native article card. Unreachable, private, oversized or unsupported images leave the draft text intact.

## Slack amplification from Compose

For a replacement Slack app, see the [workspace setup and cutover guide](slack/README.md).

Select all or none changes publishing destinations only; disconnected accounts stay unavailable. With Slack connected and Amplification enabled, check **Amplify via Slack**, choose a public channel, and edit the message before posting or scheduling. For a Slack team shared by multiple Olli workspaces, link the channel first with `/olli workspace <workspace-name>`. The app needs channel read and message write access; invite the bot if it cannot post there.

One message and one Amplification card cover the whole submission. The minute scheduler waits for every remaining destination to publish or fail, then includes only confirmed live links. No links means no message or card. Slack failures do not undo publication or the card, and ambiguous sends are not automatically repeated. Run the Rails migration before releasing the API, web client, and worker.

Campaign drafting reads up to three distinct public article URLs from the selected snippet, per-request prompt, and campaign description, in that order. Each submitted link contributes at most 4,000 characters of page text and has a three-second budget. The drafter receives the source URL and excerpt as evidence; inaccessible sources or missing facts should be noted in the explanation, not filled with placeholders. This does not run a web search, follow links found in articles, use a signed-in browser, or change the draft’s attachments.

## One-off engagements in Compose

Choose the publishing account(s), then **Schedule**. Under each destination, select the acting account's **Auto-like**, **Auto-comment**, or **Auto-repost**. Enter the comment or optional repost text and a delay of 0–1440 minutes. These actions apply only to that post. The calendar shows each action's status separately from the post.

| Network | Available actions and requirements |
| --- | --- |
| LinkedIn | Likes and comments need the acting profile's member/organization social-feed write grant. Reposts need the corresponding social write grant. Set `SCHEDULED_LINKEDIN_ACTIONS` on the API and workers to the comma-separated actions approved for your app's use case (`like,comment,repost`); unset enables none. |
| X | Comments (replies) and reposts, with optional text for a quote post. Requires tweet.write. Use the publishing account or a connected account @mentioned in the first post. No scheduled likes. |
| Facebook / Instagram | First comments from the publishing account only. Enable the appropriate Meta permission (pages_manage_engagement / instagram_manage_comments) in the app/login configuration and reconnect to verify the grant. |

Apply the Rails migration before releasing the API, client and queue workers. The existing minute scheduler looks for a confirmed external post ID and counts the delay from actual publication, not the planned time. Disallowed actions fail without affecting the post. Uncertain sends are not retried: inspect the network before taking any manual action. Deleting the event cancels pending actions; rescheduling it moves them with the post.

## API Routes (Points & Incentives)

| Method | Path | Description |
|--------|------|-------------|
| GET | `/v1/workspaces/:id/points/balance` | Current user's point balance |
| GET | `/v1/workspaces/:id/incentive_rewards` | Available rewards catalog |
| GET | `/v1/workspaces/:id/point_redemptions` | Redemption history (admin: all, member: own) |
| GET | `/v1/workspaces/:id/amplification_posts` | Amplification post feed |
| GET | `/v1/workspaces/:id/extension_token` | Current extension token |
| GET | `/v1/workspaces/:id/rss_feed_items` | RSS article feed (paginated) |

## Default writing prompts

Compose → Prompts includes shared templates for all six categories. **All** shows them alongside the workspace’s own prompts. The release migration installs missing defaults. To repair a database independently, run `bin/rails runner db/seeds/compose_prompts.rb` once in the intended environment. This loads only the prompt catalog, not the demo accounts or billing seeds. Existing templates with the same system title are left unchanged.

## Backend Configuration

### AI Providers

The Rails backend supports three AI providers for content generation, with automatic failover.
Super Admin chooses the primary and fallback provider and model on the AI Configuration page:

| Provider | Env Var | Role |
|----------|---------|------|
| Google Gemini | `GOOGLE_GEMINI_API_KEY` | Primary (default) |
| Anthropic Claude | `ANTHROPIC_API_KEY` | Fallback (default) |
| OpenAI | `OPENAI_API_KEY` | Optional; used only when chosen in Super Admin |

`GEMINI_API_KEY` is accepted as a deprecated fallback for `GOOGLE_GEMINI_API_KEY`.
New deployments should use `GOOGLE_GEMINI_API_KEY` exclusively.

Avatar chat uses `ruby-pi` `~> 0.1.5` for the agent loop, Gemini/Claude provider adapters,
tool calling, streaming, compaction, and provider fallback. Olli injects business context via
`Transform.inject_workspace_context` / `inject_user_preferences`; ruby-pi owns provider-specific
system prompt formatting, Gemini function response formatting, deep-symbolized tool arguments,
compaction summary role selection, and streaming fallback events.

Both legacy content-generation services use circuit breakers configured in
`config/initializers/circuit_breakers.rb` to prevent cascading failures during provider outages.
Avatar chat relies on ruby-pi provider retry/fallback behavior instead of app-level circuit-breaker
wrappers.

## Schema Notes

All tables use UUID primary keys (`id: :uuid`). Foreign key references to UUID tables
must specify `type: :uuid` in migrations. See `CLAUDE.md` for migration best practices.

## API Documentation (OpenAPI / Swagger)

The Olli Social API is documented with an [OpenAPI 3.0.3](https://swagger.io/specification/) specification at `docs/openapi.yaml`.

### Viewing the Docs (Swagger UI)

Swagger UI is **disabled by default** in all environments for security. To enable it:

```bash
# Development
SWAGGER_UI_ENABLED=true rails server

# Production (Fly.io) — use with caution
fly secrets set SWAGGER_UI_ENABLED=true
```

Then visit **[http://localhost:3000/api-docs](http://localhost:3000/api-docs)**.

### Validating the Spec

```bash
# Via Rake task
bundle exec rake openapi:validate

# Via RSpec (includes contract matching for AI endpoints)
bundle exec rspec spec/swagger/
```

### Avatar ruby-pi checks

```bash
# Targeted avatar/ruby-pi integration tests
bundle exec rspec spec/services/ai/avatar_service_spec.rb

# Frontend streaming hook compile check
npm run build
```

### Updating the Spec

The OpenAPI spec is a static YAML file at `docs/openapi.yaml`. To update:

1. Edit `docs/openapi.yaml` directly
2. Run `bundle exec rake openapi:validate` to check syntax and $ref resolution
3. Run `bundle exec rspec spec/swagger/openapi_spec.rb` to verify contracts match
4. Commit the changes

### Coverage

The spec covers these priority endpoint groups:
- **Auth** — sign in, sign up, sign out
- **Workspaces** — CRUD
- **Compose AI** — generate, improve, variations, hashtags, analyze, usage, campaign_generate
- **Drafts** — CRUD, publish_now, schedule
- **Campaigns** — CRUD with filtering
- **Integrations** — list, LinkedIn, Slack, Twitter (authorize, disconnect, etc.)
- **Health** — comprehensive health check

Admin, superadmin, and webhook endpoints are intentionally excluded from the public spec.
