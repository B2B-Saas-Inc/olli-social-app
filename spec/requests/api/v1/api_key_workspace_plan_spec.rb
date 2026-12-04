# frozen_string_literal: true

require "rails_helper"

# API keys are limited to workspaces whose plan includes API access. That check
# reads current_workspace, so it must run after set_current_workspace.
RSpec.describe "API key plan enforcement", type: :request do
  include_context "with every module on"

  let(:user) { create(:user) }
  let(:token) { ApiKey.generate_for(user, name: "MCP").fetch(:token) }
  let(:headers) { { "X-API-Key" => token } }

  def subscribe(workspace, slug)
    plan = SubscriptionPlan.find_or_create_by!(slug: slug) do |p|
      p.name = slug.titleize
      p.price_per_user_cents = 2900
      p.active = true
      p.features = []
      p.limits = {}
    end
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900)
  end

  def stub_oauth(service)
    allow(Social::Providers).to receive(:configured?).and_return(true)
    allow(service).to receive(:new)
      .and_return(instance_double(service, authorization_url: "https://provider.test/authorize"))
  end

  def connect_linkedin(workspace)
    create(:integration, workspace: workspace, user: user, platform: "linkedin")
    service = instance_double(Linkedin::MessagingService,
                              list_conversations: { conversations: [], paging: {} })
    allow(Linkedin::MessagingService).to receive(:new).and_return(service)
  end

  def stub_voice
    service = instance_double(Ai::VoiceService, synthesize: { audio_data: "audio", content_type: "audio/mpeg" })
    allow(Ai::VoiceService).to receive(:new).and_return(service)
  end

  # One endpoint for each controller that loads a workspace and had the plan
  # check running first.
  endpoints = [
    { method: :get, path: "visitor_sessions" },
    { method: :get, path: "pixel_configs" },
    { method: :get, path: "ai/usage" },
    { method: :get, path: "ai/avatar/conversations" },
    { method: :post, path: "ai/voice/synthesize", params: { text: "Hello" }, setup: ->(_) { stub_voice } },
    { method: :get, path: "integrations/linkedin/authorize",
      setup: ->(_) { stub_oauth(Linkedin::OAuthService) } },
    { method: :get, path: "integrations/linkedin/messaging", setup: ->(workspace) { connect_linkedin(workspace) } },
    { method: :get, path: "integrations/slack/authorize", setup: ->(_) { stub_oauth(Slack::OAuthService) } },
    { method: :get, path: "integrations/twitter/authorize", setup: ->(_) { stub_oauth(Twitter::OAuthService) } },
    { method: :get, path: "integrations/facebook/authorize", setup: ->(_) { stub_oauth(Meta::OAuthService) } },
    { method: :get, path: "integrations/instagram/authorize", setup: ->(_) { stub_oauth(Instagram::OAuthService) } }
  ]

  endpoints.each do |endpoint|
    describe "#{endpoint[:method].upcase} /v1/workspaces/:workspace_id/#{endpoint[:path]}" do
      def call(endpoint, workspace, request_headers)
        instance_exec(workspace, &endpoint[:setup]) if endpoint[:setup]
        public_send(endpoint[:method], "/v1/workspaces/#{workspace.id}/#{endpoint[:path]}",
                    params: endpoint[:params], headers: request_headers)
      end

      it "accepts an API key on a Team workspace" do
        workspace = create(:workspace, owner: user)
        subscribe(workspace, "team")

        call(endpoint, workspace, headers)

        expect(response).to have_http_status(:ok)
      end

      it "refuses an API key on a free workspace" do
        workspace = create(:workspace, owner: user)

        call(endpoint, workspace, headers)

        expect(response).to have_http_status(:payment_required)
        expect(response.parsed_body.dig("error", "message")).to eq("API access requires a Team or Custom plan.")
      end

      it "refuses an API key on a workspace its owner does not belong to" do
        workspace = create(:workspace)
        subscribe(workspace, "team")

        call(endpoint, workspace, headers)

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "with the key sent as a bearer token" do
    it "accepts it on a Team workspace addressed by slug" do
      workspace = create(:workspace, owner: user)
      subscribe(workspace, "team")

      get "/v1/workspaces/#{workspace.slug}/visitor_sessions", headers: { "Authorization" => "Bearer #{token}" }

      expect(response).to have_http_status(:ok)
    end
  end

  describe "callback order" do
    # Redeclaring `before_action :set_current_workspace` in a subclass moves it
    # behind the plan check, which then sees no workspace and refuses everyone.
    it "loads the workspace before checking its plan in every API controller" do
      Rails.application.eager_load!

      misordered = Api::V1::BaseController.descendants.select do |controller|
        filters = controller._process_action_callbacks.select { |callback| callback.kind == :before }.map(&:filter)
        load_at = filters.index(:set_current_workspace)
        check_at = filters.index(:enforce_api_key_plan!)
        load_at && check_at && load_at > check_at
      end

      expect(misordered.map(&:name)).to be_empty
    end
  end
end
