
olli Social - React SPA Frontend
The frontend application for olli.social, a social media management platform for B2B teams.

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

## API Routes (Points & Incentives)

| Method | Path | Description |
|--------|------|-------------|
| GET | `/v1/workspaces/:id/points/balance` | Current user's point balance |
| GET | `/v1/workspaces/:id/incentive_rewards` | Available rewards catalog |
| GET | `/v1/workspaces/:id/point_redemptions` | Redemption history (admin: all, member: own) |
| GET | `/v1/workspaces/:id/amplification_posts` | Amplification post feed |
| GET | `/v1/workspaces/:id/extension_token` | Current extension token |
| GET | `/v1/workspaces/:id/rss_feed_items` | RSS article feed (paginated) |

## Backend Configuration

### AI Providers

The Rails backend uses two AI providers with automatic failover:

| Provider | Env Var | Role |
|----------|---------|------|
| Google Gemini | `GOOGLE_GEMINI_API_KEY` | Primary (default) |
| Anthropic Claude | `ANTHROPIC_API_KEY` | Fallback |

`GEMINI_API_KEY` is accepted as a deprecated fallback for `GOOGLE_GEMINI_API_KEY`.
New deployments should use `GOOGLE_GEMINI_API_KEY` exclusively.

Both services use circuit breakers configured in `config/initializers/circuit_breakers.rb`
to prevent cascading failures during provider outages.

## Schema Notes

All tables use UUID primary keys (`id: :uuid`). Foreign key references to UUID tables
must specify `type: :uuid` in migrations. See `CLAUDE.md` for migration best practices.

## CI Pipeline

The CI pipeline runs on every push to `main` and on every pull request. It includes:

| Job | What it does | Blocks deploy? |
|-----|-------------|----------------|
| **RSpec** | Full test suite against PostgreSQL 16 | Yes |
| **RuboCop** | Ruby style and lint checks (rubocop-rails, rubocop-rspec) | Yes |
| **Brakeman** | Static security analysis for Rails | Yes |
| **Zeitwerk** | Eager-load check to catch autoloading issues | Yes |
| **Schema Drift** | Verifies no migrations are newer than `db/schema.rb` | Yes |
| **Bundle Audit** | Checks for known gem vulnerabilities | Yes |

All jobs must pass before merging to `main`. See `.github/workflows/ci.yml` for details.

### Schema Drift Prevention

The CI pipeline includes an automated schema drift check that compares migration timestamps
against the `db/schema.rb` version. If any migrations are newer than `schema.rb`, the check
fails. This prevents deploying with an out-of-date schema file.

To fix a schema drift failure locally:
```bash
bin/rails db:migrate
git add db/schema.rb
git commit -m "Regenerate schema.rb after migrations"
```

A rake task is also available for local validation:
```bash
bin/rails schema:drift              # Check for migrations newer than schema.rb
bin/rails schema:validate_columns   # Validate model column references against schema.rb
```
