
ollie.social API
Production-ready Rails 8 API backend for ollie.social -- a multi-tenant B2B social media management platform.

Stack
Component	Technology
Language	Ruby 3.4 (YJIT enabled)
Framework	Rails 8 (API-only)
Database	PostgreSQL 16
Background Jobs	Solid Queue (no Redis)
Caching	Solid Cache (no Redis)
WebSockets	Solid Cable / ActionCable (no Redis)
Auth	Devise + devise-jwt
OAuth	OmniAuth (Google SSO)
Authorization	Pundit
File Storage	Active Storage (local / S3)
Rate Limiting	Rack::Attack
Feature Flags	Flipper + ActiveRecord adapter
Billing	Stripe
Serialization	jsonapi-serializer
Pagination	Pagy
Encryption	attr_encrypted
Deployment	Fly.io
Prerequisites
Ruby 3.4.0
PostgreSQL 16+
Docker & Docker Compose (for containerized development)
Quick Start (Docker)
# 1. Clone  
git clone https://github.com/your-org/ollie-social-api.git  
cd ollie-social-api

# 2. Environment  
cp .env.example .env  
# Edit .env with your actual values

# 3. Start services  
docker-compose up -d

# 4. Setup database  
docker-compose exec web rails db:create db:migrate db:seed

# API is running at http://localhost:3000  
Quick Start (Local)
# 1. Install Ruby 3.4.0  
rbenv install 3.4.0 && rbenv local 3.4.0

# 2. Install dependencies  
bundle install

# 3. Environment  
cp .env.example .env

# 4. Database  
rails db:create db:migrate db:seed

# 5. Start server  
rails server -p 3000  
Seed Data (Development)
After running db:seed, you get:

Account	Email	Password
Admin (superadmin)	admin@ollie.social	password123!
Member	member@ollie.social	password123!
Workspace: ollie-demo (slug)

Plans: Free, Team ($29/user/month), Custom ($49/user/month)

Feature Flags: 16 default flags enabled (ai_content_generation, linkedin_integration, etc.)

API Documentation
Base URL
All endpoints are prefixed with /api/v1.

Authentication
JWT Bearer token in the Authorization header:

Authorization: Bearer <jwt_token>  
Sign In
POST /api/v1/auth/sign_in  
Body: { "user": { "email": "admin@ollie.social", "password": "password123!" } }  
Response: { "data": { ... }, "message": "Signed in successfully." }  
Header: Authorization: Bearer <token>  
Sign Up
POST /api/v1/auth/sign_up  
Body: { "user": { "email": "new@example.com", "password": "securepass123", "display_name": "New User" } }  
Sign Out
DELETE /api/v1/auth/sign_out  
Header: Authorization: Bearer <token>  
Google SSO
GET /api/v1/auth/google_oauth2 -> Redirects to Google  
GET /api/v1/auth/google_oauth2/callback -> Returns JWT  
Workspaces
GET    /api/v1/workspaces                    # List user's workspaces  
POST   /api/v1/workspaces                    # Create workspace  
GET    /api/v1/workspaces/:id                # Show workspace  
PATCH  /api/v1/workspaces/:id                # Update workspace  
DELETE /api/v1/workspaces/:id                # Delete workspace  
Workspace-Scoped Resources
All nested under /api/v1/workspaces/:workspace_id/:

Resource	Endpoints
/memberships	GET, GET/:id, PATCH/:id, DELETE/:id
/invitations	GET, POST, DELETE/:id, POST/:id/accept
/teams	GET, GET/:id, POST, PATCH/:id, DELETE/:id
/teams/:id/memberships	GET, POST, DELETE/:id
/campaigns	GET, GET/:id, POST, PATCH/:id, DELETE/:id
/campaigns/:id/assignments	GET, POST, DELETE/:id
/drafts	GET, GET/:id, POST, PATCH/:id, DELETE/:id
/assets	GET, GET/:id, POST, PATCH/:id, DELETE/:id
/calendar_events	GET, GET/:id, POST, PATCH/:id, DELETE/:id
/notifications	GET, PATCH/:id, DELETE/:id, POST/mark_all_read
/onboarding	GET, PATCH
/checklist	GET, PATCH/:id
/support_tickets	GET, GET/:id, POST, PATCH/:id
/support_tickets/:id/messages	GET, POST
/feature_flags	GET
/analytics	GET
/leaderboard	GET
Admin Endpoints
Require superadmin: true on the user.

GET/PATCH/DELETE /api/v1/admin/workspaces/:id  
POST /api/v1/admin/workspaces/:id/suspend  
POST /api/v1/admin/workspaces/:id/unsuspend  
GET/PATCH/DELETE /api/v1/admin/users/:id  
GET/POST/PATCH /api/v1/admin/subscription_plans  
GET/POST/PATCH/DELETE /api/v1/admin/feature_flags  
Response Format
Success (single resource):

{  
  "data": {  
    "id": "uuid",  
    "type": "resource_type",  
    "attributes": { ... }  
  }  
}  
Success (paginated list):

{  
  "data": [ ... ],  
  "meta": {  
    "page": 1,  
    "per_page": 25,  
    "total_count": 42,  
    "total_pages": 2  
  }  
}  
Error:

{  
  "error": {  
    "code": "not_found",  
    "message": "Resource not found",  
    "details": ["..."]  
  }  
}  
Pagination
All list endpoints support:

?page=1 (default: 1)
?per_page=25 (default: 25, max: 100)
Filtering
Most list endpoints support query parameters:

?q=search_term (text search)
?status=active (enum filters)
?platform=linkedin (platform filters)
?start_date=2025-01-01&end_date=2025-12-31 (date range)
Architecture
Multi-Tenancy
Every workspace-scoped resource includes workspace_id. Controllers resolve the workspace from the URL and scope all queries:

current_workspace.campaigns.find(params[:id])  
# Never: Campaign.find(params[:id])  
Authorization (Pundit)
Four workspace roles: admin, member, influencer, vip.
Policies check both role and ownership.

Background Jobs (Solid Queue)
Jobs are processed by Solid Queue (database-backed, no Redis):

integrations queue: LinkedIn sync, Slack events
analytics queue: Nightly aggregation
billing queue: Stripe webhook processing
enrichment queue: Prospect data enrichment
mailers queue: Lifecycle emails
default queue: Usage tracking, misc
Feature Flags (Flipper)
Check flags per-workspace or globally:

FeatureFlagService.enabled?("ai_content_generation", workspace: current_workspace)  
Testing
bundle exec rspec                    # Run all tests  
bundle exec rspec spec/models/       # Run model tests only  
bundle exec rspec spec/requests/     # Run request tests only  
COVERAGE=true bundle exec rspec      # With coverage report  
bundle exec brakeman                 # Security scan  
bundle exec bundler-audit check      # Dependency audit  
bundle exec rubocop                  # Code style  
Deployment (Fly.io)
# First-time setup  
fly launch  
fly postgres create --name ollie-social-db

# Set secrets  
fly secrets set SECRET_KEY_BASE=$(rails secret)  
fly secrets set DEVISE_JWT_SECRET_KEY=$(rails secret)  
fly secrets set ENCRYPTION_KEY=$(openssl rand -hex 16)  
# ... set remaining secrets from .env.example

# Deploy  
fly deploy

# Migrations run automatically via release_command in fly.toml  
# Manual migration: fly ssh console -C "bin/rails db:migrate"  
Project Structure
app/  
  channels/         ActionCable channels  
  controllers/  
    api/v1/         All API controllers  
      auth/         Authentication (Devise)  
      admin/        Superadmin endpoints  
  jobs/             Solid Queue background jobs  
  models/  
    concerns/       WorkspaceScoped, Auditable  
  policies/         Pundit authorization policies  
  serializers/      JSONAPI serializers  
  services/         Business logic services  
config/  
  environments/     Per-environment config  
  initializers/     Devise, CORS, Rack::Attack, Flipper, etc.  
db/  
  migrate/          Database migrations  
  seeds.rb          Seed data  
License
Proprietary. All rights reserved.

