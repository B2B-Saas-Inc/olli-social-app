Rails.application.routes.draw do

Health check
get "up" => "rails/health#show", as: :rails_health_check

namespace :api do
namespace :v1 do
# ── Authentication ──
devise_for :users,
path: "auth",
path_names: {
sign_in: "sign_in",
sign_out: "sign_out",
registration: "sign_up"
},
controllers: {
sessions: "api/v1/auth/sessions",
registrations: "api/v1/auth/registrations",
passwords: "api/v1/auth/passwords",
confirmations: "api/v1/auth/confirmations"
}

  # Google OAuth callback  
  get  "auth/google_oauth2",          to: "auth/omniauth_callbacks#passthru"  
  get  "auth/google_oauth2/callback", to: "auth/omniauth_callbacks#google_oauth2"  
  post "auth/google_oauth2/callback", to: "auth/omniauth_callbacks#google_oauth2"

  # ── Current User Profile ──  
  resource :profile, controller: "users", only: [:show, :update, :destroy]

  # ── Workspaces ──  
  resources :workspaces do  
    # Memberships  
    resources :memberships, controller: "workspace_memberships", only: [:index, :show, :update, :destroy]

    # Invitations  
    resources :invitations, controller: "workspace_invitations", only: [:index, :create, :destroy] do  
      member do  
        post :accept  
      end  
    end

    # Teams  
    resources :teams, only: [:index, :show, :create, :update, :destroy] do  
      resources :memberships, controller: "team_memberships", only: [:index, :create, :destroy]  
    end

    # Campaigns  
    resources :campaigns, only: [:index, :show, :create, :update, :destroy] do  
      resources :assignments, controller: "campaign_assignments", only: [:index, :create, :destroy]  
    end

    # Content  
    resources :drafts, only: [:index, :show, :create, :update, :destroy]  
    resources :assets, only: [:index, :show, :create, :update, :destroy]  
    resources :calendar_events, only: [:index, :show, :create, :update, :destroy]

    # Notifications  
    resources :notifications, only: [:index, :update, :destroy] do  
      collection do  
        post :mark_all_read  
      end  
    end

    # Onboarding  
    resource :onboarding, controller: "onboarding", only: [:show, :update]  
    resources :checklist, controller: "checklist", only: [:index, :update]

    # Support  
    resources :support_tickets, only: [:index, :show, :create, :update] do  
      resources :messages, controller: "support_ticket_messages", only: [:index, :create]  
    end

    # Feature Flags  
    get :feature_flags, to: "feature_flags#index"

    # Analytics & Leaderboard  
    get :analytics,   to: "analytics#index"  
    get :leaderboard, to: "leaderboard#index"  
  end

  # ── Admin ──  
  namespace :admin do  
    resources :workspaces, only: [:index, :show, :update, :destroy] do  
      member do  
        post :suspend  
        post :unsuspend  
      end  
    end  
    resources :users, only: [:index, :show, :update, :destroy]  
    resources :subscription_plans, only: [:index, :show, :create, :update]  
    resources :feature_flags, only: [:index, :create, :update, :destroy]  
  end  
end  
end
end

