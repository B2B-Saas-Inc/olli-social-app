# frozen_string_literal: true

# NOTE: This file shows the complete routes including all Phase 6 additions.
# New routes are marked with comments.

Rails.application.routes.draw do
  # Link in bio pages: on BIO_PAGE_DOMAIN (/:handle), and at the root of a
  # workspace's own domain that has a page. Before the short-link routes, which
  # share those domains' roots.
  constraints(BioPages::DomainConstraint) do
    get "/", to: "public_bio_pages#home", format: false, as: :bio_pages_home
    get "/robots.txt", to: "public_bio_pages#robots", format: false, as: :bio_pages_robots
    get "/_fonts/:id", to: "public_fonts#show", format: false, as: :bio_font
    get ":handle/report", to: "public_bio_pages#report_form", format: false, as: :bio_page_report_form
    post ":handle/report", to: "public_bio_pages#report", format: false, as: :bio_page_report
    post ":handle/subscribe", to: "public_bio_pages#subscribe", format: false, as: :bio_page_subscribe
    get ":handle", to: "public_bio_pages#show", format: false, as: :bio_page
    get ":handle/:code", to: "short_link_redirects#show", format: false, as: :bio_link_redirect
    match "*path", to: "public_bio_pages#missing", via: :all, format: false
  end
  constraints(BioPages::RootConstraint) do
    get "/", to: "public_bio_pages#root", format: false, as: :bio_page_root
    get "/_fonts/:id", to: "public_fonts#show", format: false, as: :bio_page_root_font
    get "/report", to: "public_bio_pages#report_form", format: false, as: :bio_page_root_report_form
    post "/report", to: "public_bio_pages#report", format: false, as: :bio_page_root_report
    post "/subscribe", to: "public_bio_pages#subscribe", format: false, as: :bio_page_root_subscribe
  end

  # Short links, on Olli's short domain and workspaces' own domains only. First,
  # so that nothing else in the app answers on those hosts.
  constraints(ShortLinks::Hosts) do
    get ":code", to: "short_link_redirects#show", format: false, as: :short_link_redirect
    get "/", to: "short_link_redirects#missing", as: :short_link_home
    match "*path", to: "short_link_redirects#missing", via: :all, format: false
  end

  # Health check -- Rails built-in (minimal, for container probes)
  get "up" => "rails/health#show", as: :rails_health_check

  # Custom health check -- comprehensive checks including database,
  # cache, and Solid Queue worker health. Returns 200 if all systems
  # are operational, 503 with diagnostic details if degraded.
  get "health", to: "health#show"

  # -- Swagger UI (gated by SWAGGER_UI_ENABLED env var) --
  if ENV["SWAGGER_UI_ENABLED"] == "true"
    get  "api-docs",              to: "swagger_ui#index"
    get  "api-docs/openapi.yaml", to: "swagger_ui#spec"
  end

  # -- OAuth for AI agents (Claude, ChatGPT, other MCP clients). See AgentOAuth. --
  get ".well-known/oauth-authorization-server", to: "oauth/metadata#show", format: false
  scope path: "oauth", module: "oauth", format: false do
    post "register", to: "registrations#create", as: :agent_oauth_register
    post "token", to: "tokens#create", as: :agent_oauth_token
    post "revoke", to: "tokens#revoke", as: :agent_oauth_revoke
  end

  # [Phase 6] PostHog reverse proxy for ad-blocker bypass
  match "ingest/*path", to: "posthog_proxy#proxy", via: :all, format: false

  scope path: "v1", module: "api/v1" do
    # -- Authentication --
    devise_for :users,
               path: "auth",
               singular: :user,
               class_name: "User",
               path_names: {
                 sign_in: "sign_in",
                 sign_out: "sign_out"
               },
               controllers: {
                 sessions: "api/v1/auth/sessions",
                 passwords: "api/v1/auth/passwords",
                 confirmations: "api/v1/auth/confirmations"
               },
               skip: [:registrations]

    # Sign-up is the only registration route. Devise's account update, account
    # deletion and form routes are left out: profile edits and account deletion
    # are on /v1/profile.
    devise_scope :user do
      post "auth/sign_up", to: "auth/registrations#create", as: :user_registration
    end

    # Google OAuth callback
    get  "auth/google_oauth2",          to: "auth/omniauth_callbacks#passthru"
    get  "auth/google_oauth2/callback", to: "auth/omniauth_callbacks#google_oauth2"
    post "auth/google_oauth2/callback", to: "auth/omniauth_callbacks#google_oauth2"

    # OAuth code exchange: frontend POSTs the exchange code to receive a JWT.
    # This keeps the JWT out of URLs entirely (HIGH-3 security fix).
    post "auth/exchange", to: "auth/omniauth_callbacks#exchange"

    resource :newsletter_destination, only: :show
    # -- Current User Profile --
    resource :profile, controller: "users", only: %i[show update destroy] do
      resources :api_keys, only: %i[index create destroy]
      resource :support_identity, only: :show
      resources :agent_connections, only: %i[index destroy]
    end

    # The consent step of agent sign-in, for the web app's /oauth/authorize page
    resource :agent_authorization, path: "oauth/authorization", only: %i[show create]

    # -- Token-based Invitation Acceptance (no workspace_id needed) --
    get  "invitations/:token",        to: "invitation_acceptances#show"
    post "invitations/:token/accept", to: "invitation_acceptances#accept"

    # -- Post previews: a shared link anyone can open, and its resolution for people who are signed in --
    get "public/post_previews/:token", to: "public_post_previews#show", format: false
    get "post_previews/:token/resolve", to: "post_preview_resolutions#show", format: false

    # -- Contact Sales (no workspace needed) --
    post "contact_sales", to: "contact_sales#create"

    match "webhooks/company_inbox/meta", to: CompanyInbox::MetaWebhook.new, via: %i[get post]

    # -- Workspaces --
    scope "workspaces/:workspace_id/inbox", controller: "company_inbox" do
      get "mailboxes", action: :mailboxes
      match "mailboxes/:id", action: :configure, via: %i[put delete]
      get "conversations", action: :conversations
      get "conversations/:id/messages", action: :messages
      patch "conversations/:id/read", action: :read
      post "conversations/:id/replies", action: :reply
    end

    resources :workspaces do
      # Domain verification
      resource :domain_verification, only: %i[show create], controller: "domain_verifications" do
        post :verify, on: :member
      end

      # Memberships
      resources :memberships, controller: "workspace_memberships", only: %i[index show update destroy]

      # The caller's own interface preferences in this workspace
      get "me/preferences", to: "preferences#show", as: :my_preferences
      patch "me/preferences", to: "preferences#update"
      get "me/nav_counts", to: "nav_counts#show", as: :my_nav_counts

      # The caller's goals, streak, next actions and dashboard blocks (spec 9, 10, 12.4)
      get "me/goals", to: "me/goals#index", as: :my_goals
      post "me/goals", to: "me/goals#create"
      match "me/goals/:id", to: "me/goals#update", via: %i[patch put], as: :my_goal
      delete "me/goals/:id", to: "me/goals#destroy"
      get "me/streak", to: "me/streaks#show", as: :my_streak
      get "me/next_actions", to: "me/next_actions#index", as: :my_next_actions
      get "me/dashboard", to: "me/dashboards#show", as: :my_dashboard

      # Invitations
      resources :invitations, controller: "workspace_invitations", only: %i[index create destroy] do
        post :resend, on: :member
      end

      # Importing members from Slack or Google Workspace, with seat billing
      get "member_import/slack", to: "member_imports#slack", as: :member_import_slack
      get "member_import/google/authorize", to: "integrations/google_directory#authorize",
                                            as: :member_import_google_authorize
      get "member_import/google/:import_id", to: "member_imports#google", as: :member_import_google
      post "member_import/preview", to: "member_imports#preview", as: :member_import_preview
      post "member_import", to: "member_imports#create", as: :member_import

      # Teams
      resources :teams, only: %i[index show create update destroy] do
        resources :memberships, controller: "team_memberships", only: %i[index create destroy]
      end

      # Campaigns
      resources :campaigns, only: %i[index show create update destroy] do
        resources :assignments, controller: "campaign_assignments", only: %i[index create destroy]
        resources :rss_feeds, only: %i[index create destroy], controller: "campaign_rss_feeds"
      end

      # RSS Feeds
      resources :rss_feeds, only: %i[index show create update destroy] do
        member { post :sync }
      end
      resources :rss_feed_items, only: %i[index show]

      # Feed (redesign phase 1)
      resources :feed_items, only: %i[index show create] do
        collection { post :preview }
        member do
          post :approve
          post :dismiss
          post :restore
          post :pin
          delete :pin, action: :unpin
          get :image
        end
      end
      resource :feed_settings, only: %i[show update]
      resources :posting_windows, only: %i[index show create update destroy]
      resource :posting_settings, only: %i[show update]
      get "posting_slots", to: "posting_slots#index"
      get "posting_slots/next", to: "posting_slots#next"

      # Automations (redesign phase 3)
      resources :automations, only: %i[index show create update destroy] do
        member do
          post :enable
          post :disable
          post :test
          post :rotate_secret
        end
        resources :runs, only: :index, controller: "automation_runs"
      end

      # Keyword comments answered with a private message
      resources :comment_campaigns, only: %i[index show create update destroy] do
        collection { get :posts }
        member do
          post :enable
          post :disable
          get :contacts
        end
      end

      # -- Phase 5: ICPs, Industries, Products --
      resources :icps do
        collection { post :import }
      end
      resources :industries do
        collection { post :import }
      end
      resources :products do
        resources :memberships, controller: "product_memberships", only: %i[index create destroy]
      end

      # AI
      namespace :ai do
        post :generate,           controller: "workspaces", action: :generate
        post :improve,            controller: "workspaces", action: :improve
        post :variations,         controller: "workspaces", action: :variations
        post :hashtags,           controller: "workspaces", action: :hashtags
        post :analyze,            controller: "workspaces", action: :analyze
        get  :usage,              controller: "workspaces", action: :usage
        post :campaign_generate,  controller: "workspaces", action: :campaign_generate

        post   "avatar/chat",              controller: "avatar", action: :chat
        get    "avatar/chat_stream",       controller: "avatar", action: :chat_stream
        get    "avatar/conversations",     controller: "avatar", action: :conversations
        get    "avatar/conversations/:id", controller: "avatar", action: :show_conversation,    as: :avatar_conversation
        delete "avatar/conversations/:id", controller: "avatar", action: :destroy_conversation, as: :avatar_destroy_conversation

        post "voice/synthesize", controller: "voice", action: :synthesize
        post "voice/transcribe", controller: "voice", action: :transcribe
      end

      # Content
      resources :drafts, only: %i[index show create update destroy] do
        member do
          post :publish_now, controller: "draft_publishing"
          post :schedule,    controller: "draft_publishing"
          post :approve,     controller: "draft_approvals"
          post :reject,      controller: "draft_approvals"
          post :suggest_time, controller: "draft_suggestions", action: "create"
        end
      end
      resources :assets, only: %i[index show create update destroy] do
        post :link_image, on: :collection
        post :start_upload, on: :collection, controller: "asset_video_uploads", action: :start
        post :finish_upload, on: :collection, controller: "asset_video_uploads", action: :finish
        post :import, on: :collection, controller: "asset_video_uploads", action: :import
        resources :renditions, only: %i[create update destroy], controller: "asset_renditions"
      end

      # Studio: post designs as templates (read from a screenshot, designed from
      # a description, built by hand or brought in from Figma), filled in and
      # exported
      resources :studio_templates, path: "studio/templates", only: %i[index show create update destroy] do
        collection do
          post :generate, to: "studio_template_starts#generate"
          post :blank, to: "studio_template_starts#blank"
          post :figma, to: "studio_template_starts#figma"
        end
        member do
          post :duplicate
          post :retry
          get :source
          post :suggest_copy
        end
        resources :renders, controller: "studio_renders", only: %i[index create] do
          post :draw, on: :collection
        end
      end
      resource :brand_kit, only: %i[show update] do
        resources :fonts, controller: "brand_fonts", only: %i[index create destroy] do
          get :file, on: :member
        end
        get :google_fonts, to: "brand_fonts#google"
      end
      # The kit's old address, while open browser tabs still use it.
      resource :studio_brand_kit, path: "studio/brand_kit", controller: "brand_kits", only: %i[show update]
      resources :studio_images, path: "studio/images", only: :show
      resources :studio_feed_items, path: "studio/feed_items", only: :index do
        get :image, on: :member
      end
      resources :calendar_events, only: %i[index show create update destroy] do
        post :retry, on: :member
        post :retry_thumbnail, on: :member
        member do
          get :preview, to: "post_previews#show"
          get :preview_link, to: "post_preview_links#show"
          post :preview_link, to: "post_preview_links#create"
          delete :preview_link, to: "post_preview_links#destroy"
        end
      end

      # Personal profiles and company pages, and publishing to them
      resources :social_accounts, only: %i[index update] do
        put :company_page, on: :collection
      end
      resources :social_connections, only: [:destroy] do
        post :refresh, on: :member
      end
      resources :social_posts, only: [:create]
      # Outbound calls when a post is published or fails (docs/webhooks.md)
      resources :webhook_endpoints, only: %i[index show create update destroy] do
        post :test, on: :member
      end

      resource :short_link_settings, only: %i[show update]
      resources :short_links, only: %i[index create]
      resource :bio_page, only: %i[show create update] do
        get :handle_check
        get :analytics
        get :profiles
        resources :signups, only: %i[index destroy], controller: "bio_signups" do
          collection do
            get :export
            post :test_webhook
          end
          post :resend, on: :member
        end
        resources :items, only: %i[create update destroy], controller: "bio_items" do
          post :reorder, on: :collection
        end
      end
      resources :short_link_domains, only: %i[index create destroy] do
        post :check, on: :member
      end
      resources :mentions, only: %i[index create] do
        collection do
          get :suggestions
          get :bluesky
        end
      end
      resource  :plan_features, only: [:show], controller: "plan_features"

      # Notifications
      resources :notifications, only: %i[index update destroy] do
        collection do
          post :mark_all_read
        end
      end

      # [Phase 6] Notification Preferences
      resource :notification_preferences, only: %i[show update]

      # Onboarding
      resource :onboarding, controller: "onboarding", only: %i[show update]
      resources :checklist, controller: "checklist", only: %i[index update]

      # Support
      resources :support_tickets, only: %i[index show create update] do
        resources :messages, controller: "support_ticket_messages", only: %i[index create]
      end

      # Feature Flags
      get :feature_flags, to: "feature_flags#index"

      # Analytics & Leaderboard
      get :analytics, to: "analytics#index"
      get "analytics/posts", to: "analytics#posts"
      get "analytics/employees", to: "analytics#employees"
      post "analytics/sync_x", to: "analytics#sync_x"
      get :leaderboard, to: "leaderboard#index"

      # Tracked Profiles (VIP + Influencer)
      resources :tracked_profiles, only: %i[index show create update destroy]

      # Compose Prompts & Writing Samples
      resources :compose_prompts, only: %i[index create update destroy]
      resources :writing_samples, only: %i[index create destroy]
      # Agent runs a person starts (ai-agents flag)
      resources :agent_runs, only: %i[index show create]
      # The signed-in person's weekly plan (ai-agents flag)
      resource :weekly_plan, only: %i[show update] do
        post :start
      end
      # The agents' shared context (ai-agents flag)
      resources :context_entries, only: %i[index create update destroy] do
        member do
          post :approve
          post :reject
          get :history
        end
        post :refresh_voice, on: :collection
        post :refresh_insights, on: :collection
      end

      # Incentives & Rewards
      resources :incentive_rewards, only: %i[index show create update destroy]
      resources :point_redemptions, only: %i[index create] do
        member do
          post :approve
          post :reject
          post :fulfill
        end
      end

      # Points balance (read-only for current user)
      get "points/balance", to: "points#balance"

      # Chrome Extension token management (JWT auth)
      resource :extension_token, only: %i[show create destroy], controller: "extension_tokens"

      # Chrome Extension analytics snapshots (profile views, search appearances, SSI)
      resources :extension_snapshots, only: [:index], controller: "extension_snapshots"

      # [Phase 6] LinkedIn Analytics
      resource :linkedin_analytics, only: [:show]

      # [Phase 6] Amplification
      resources :amplification_posts, only: %i[index show create destroy] do
        get :preview, on: :collection
        resources :participants, controller: "amplification_participants", only: %i[create destroy]
        resources :actions, controller: "amplification_actions", only: :create do
          collection do
            post :self_report
            post :suggest_comment
          end
        end
      end

      # Billing
      resource :billing, controller: "billing", only: [:show] do
        post :checkout
        post :portal
        post :trial
        get  :invoices
      end

      # Prospecting Pixel
      resources :pixel_configs, only: %i[index create destroy] do
        member { get :snippet }
      end
      resources :visitor_sessions, only: %i[index show] do
        collection { get :stats }
        member { post :enrich }
      end

      # Integrations index (list all connected integrations for workspace)
      get :integrations, to: "integrations#index"

      # Integrations
      namespace :integrations do
        # LinkedIn
        scope path: "linkedin", controller: "linkedin" do
          get    :authorize
          get    :callback
          delete :disconnect
          post   :sync
          get    :organizations
          get    :analytics
          get    :mentions
          patch  :select_organization

          scope path: "messaging", controller: "linkedin/messaging" do
            get  "/",                          action: :conversations
            get  ":conversation_id/messages",  action: :messages
            post ":conversation_id/reply",     action: :reply
          end
        end

        # Slack
        scope path: "slack", controller: "slack" do
          get    :authorize
          get    :callback
          delete :disconnect
          get    :channels
        end

        # Twitter/X
        scope path: "twitter", controller: "twitter" do
          get    :authorize
          get    :callback
          delete :disconnect
        end

        # Facebook Pages
        get "facebook/authorize", to: "facebook#authorize"

        get "youtube/authorize", to: "youtube#authorize"
        get "bluesky/authorize", to: "bluesky#authorize"
        get "threads/authorize", to: "threads#authorize"

        # Instagram professional accounts
        get "instagram/authorize", to: "instagram#authorize"

        # Figma, for Studio imports: each member's own sign-in
        scope path: "figma", controller: "figma" do
          get    :status
          get    :authorize
          delete :disconnect
        end
      end
    end

    # -- Chrome Extension API (token-based auth, not JWT) --
    scope path: "extension", controller: "extension" do
      post :analytics
      get  :status
      post :clips
      get  :reddit_posts, action: :reddit_options
      post :reddit_posts
    end

    # -- Integration Webhooks (no auth, top-level) --
    namespace :integrations do
      get "linkedin/callback", to: "linkedin#callback"

      post "slack/events",      to: "slack_events#create"
      post "slack/commands",    to: "slack_commands#create"
      post "slack/interactive", to: "slack_interactive#create"
      get  "slack/callback",    to: "slack#callback"

      get "twitter/callback", to: "twitter#callback"
      get "figma/callback", to: "figma#callback"
      get "facebook/callback", to: "facebook#callback"
      get "youtube/callback", to: "youtube#callback"
      get "google_directory/callback", to: "google_directory#callback"
      get "bluesky/client-metadata", to: "bluesky#metadata"
      get "bluesky/callback", to: "bluesky#callback"
      get "threads/callback", to: "threads#callback"
      get "instagram/callback", to: "instagram#callback"
    end

    # -- Webhooks (no auth) --
    namespace :webhooks do
      post :stripe, to: "stripe#receive"
      post :enrichment, to: "enrichment#receive"
    end

    # Automation webhooks (redesign phase 3): signed per automation (spec 7.3).
    post "hooks/in/:token", to: "webhooks/automation_hooks#receive", as: :automation_hook

    # Public pixel tracking (no auth)
    scope path: "pixel/:pixel_id" do
      get  "track.gif", to: "pixel#track", as: :pixel_track
      post "identify",  to: "pixel#identify", as: :pixel_identify
    end

    # -- Avatar Tool Schemas (MCP sync endpoint) --
    # Exposes AvatarToolRegistry schemas for olli-social-mcp to import.
    # No workspace context required — authenticated via MCP_SHARED_SECRET.
    namespace :ai do
      resources :avatar_schemas, only: [:index]
    end

    # -- Admin --
    namespace :admin do
      resources :short_links, only: [] do
        post :disable, on: :collection
      end
      resources :bio_pages, only: [] do
        get :reports, on: :collection
        member do
          post :disable
          post :enable
          patch :handle
        end
      end
      resources :workspaces, only: %i[index show update destroy] do
        member do
          post  :suspend
          post  :unsuspend
          post  :impersonate
          patch :update_subscription
        end

        # Manual invoices for enterprise billing
        resources :manual_invoices, only: [:create] do
          member do
            patch :mark_paid
          end
        end
      end

      resources :users, only: %i[index show update destroy] do
        member do
          post :disable
          post :enable
          post :reset_password
          post :toggle_superadmin
          post :add_to_workspace
          patch :update_membership
          delete :remove_from_workspace
        end
      end

      resources :subscription_plans, only: %i[index show create update] do
        member do
          post :archive
        end
      end

      resources :feature_flags, only: %i[index show create update destroy] do
        member do
          get :audit_log
        end
      end

      resource :ai_config, controller: "ai_config", only: %i[show update] do
        post  :test,           on: :collection
        get   :models,         on: :collection
        get   :catalog,        on: :collection
        post  :reset,          on: :collection
        get   :prompts,        on: :collection
        patch :update_prompts, on: :collection
      end

      resources :prompt_evals, only: %i[index show create] do
        post :accept, on: :member
      end

      resource :ai_dashboard, controller: "ai_dashboard", only: [:show] do
        get :workspace_usage, on: :collection
      end

      resources :notifications, only: %i[index create] do
        collection do
          get :stats
        end
      end

      resources :audit_logs, only: [:index]

      resources :compose_prompts, only: %i[index create update destroy]
    end
  end
end
