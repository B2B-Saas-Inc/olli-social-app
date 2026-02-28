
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
