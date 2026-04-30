
olli Social - React SPA Frontend
The frontend application for olli.social, a social media management platform for B2B teams.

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
