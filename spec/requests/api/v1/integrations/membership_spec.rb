# frozen_string_literal: true

require "rails_helper"

module IntegrationMembershipSpec
  OAUTH_SERVICES = {
    "linkedin" => "Linkedin::OAuthService",
    "slack" => "Slack::OAuthService",
    "twitter" => "Twitter::OAuthService",
    "facebook" => "Meta::OAuthService",
    "instagram" => "Instagram::OAuthService"
  }.freeze

  # Every workspace-scoped integration route except the OAuth callbacks.
  ACTIONS = [
    [:get, "integrations"],
    [:get, "integrations/linkedin/authorize"],
    [:delete, "integrations/linkedin/disconnect"],
    [:post, "integrations/linkedin/sync"],
    [:get, "integrations/linkedin/organizations"],
    [:get, "integrations/linkedin/analytics"],
    [:get, "integrations/linkedin/mentions"],
    [:patch, "integrations/linkedin/select_organization", { organization_id: "42" }],
    [:get, "integrations/linkedin/messaging"],
    [:get, "integrations/linkedin/messaging/c1/messages"],
    [:post, "integrations/linkedin/messaging/c1/reply", { message: "Hello" }],
    [:get, "integrations/slack/authorize"],
    [:delete, "integrations/slack/disconnect"],
    [:get, "integrations/slack/channels"],
    [:get, "integrations/twitter/authorize"],
    [:delete, "integrations/twitter/disconnect"],
    [:get, "integrations/facebook/authorize"],
    [:get, "integrations/instagram/authorize"],
    [:get, "integrations/threads/authorize"],
    [:get, "integrations/bluesky/authorize"],
    [:get, "integrations/youtube/authorize"],
    [:get, "integrations/figma/status"],
    [:get, "integrations/figma/authorize"],
    [:delete, "integrations/figma/disconnect"]
  ].freeze
end

# Integration controllers skip Pundit, so each action has to require an active
# membership itself.
RSpec.describe "Integration membership checks", :x_on_plan, type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:user) { create(:user) }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    allow(Rails).to receive(:cache).and_return(cache)
    stub_const("ENV", ENV.to_h.merge("FRONTEND_URL" => "https://app.test", "FIGMA_CLIENT_ID" => "fid", "FIGMA_CLIENT_SECRET" => "fsecret",
                                     "FIGMA_REDIRECT_URI" => "https://api.test/v1/integrations/figma/callback"))
    allow(Social::Providers).to receive(:configured?).and_return(true)
    allow(Figma::OAuthService).to receive(:configured?).and_return(true)
    stub_provider_calls
  end

  def stub_provider_calls
    IntegrationMembershipSpec::OAUTH_SERVICES.each_value do |name|
      service = name.constantize
      allow(service).to receive(:new)
        .and_return(instance_double(service, authorization_url: "https://provider.test/authorize"))
    end
    url = "https://provider.test/authorize"
    allow(Threads::OAuthService).to receive(:authorization_url).and_return(url)
    allow(Youtube::OAuthService).to receive(:authorize).and_return(url)
    allow(Bluesky::OAuthService).to receive(:new).and_return(instance_double(Bluesky::OAuthService, private_pem: "fixture", authorize: url))
    stub_linkedin_calls
    allow(Slack::ChannelService).to receive(:new)
      .and_return(instance_double(Slack::ChannelService, list_channels: { channels: [], next_cursor: nil }))
  end

  def stub_linkedin_calls
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_feature_access!: nil))
    allow(Linkedin::OrganizationService).to receive(:new)
      .and_return(instance_double(Linkedin::OrganizationService, fetch_organizations: []))
    allow(Linkedin::PostService).to receive(:new)
      .and_return(instance_double(Linkedin::PostService, fetch_analytics: {}))
    allow(Linkedin::MentionsService).to receive(:new)
      .and_return(instance_double(Linkedin::MentionsService, fetch_mentions: []))
    allow(Linkedin::MessagingService).to receive(:new).and_return(
      instance_double(Linkedin::MessagingService,
                      list_conversations: { conversations: [], paging: {} },
                      get_messages: { messages: [], paging: {} },
                      send_reply: { message: {} })
    )
    allow(Social::AccountSync).to receive(:new)
      .and_return(instance_double(Social::AccountSync, linkedin: [], linkedin_from_settings: nil))
  end

  def join(role: :member, status: :active)
    create(:workspace_membership, user: user, workspace: workspace, role: role, status: status)
  end

  # The caller's own connection and a teammate's, for the platform in the path.
  def connect(path)
    platform = path.split("/")[1]
    # A Figma sign-in is not an integration row; figma_spec covers whose it is.
    return [] if platform.nil? || platform == "figma"

    [workspace.owner, user].map do |holder|
      create(:integration, workspace: workspace, user: holder, platform: platform)
    end
  end

  def call(method, path, params = nil, headers: auth_headers_for(user))
    public_send(method, "/v1/workspaces/#{workspace.slug}/#{path}", params: params, headers: headers)
  end

  IntegrationMembershipSpec::ACTIONS.each do |method, path, params|
    describe "#{method.upcase} /v1/workspaces/:workspace_id/#{path}" do
      [%i[admin inactive], %i[member inactive], %i[member pending]].each do |role, status|
        it "refuses #{status == :inactive ? "an inactive" : "a pending"} #{role}" do
          join(role: role, status: status)
          connections = connect(path)

          expect { call(method, path, params) }.not_to have_enqueued_job

          expect(response).to have_http_status(:forbidden)
          expect(connections.map { |c| c.reload.status }).to all(eq("active"))
          expect(connections.map(&:platform_settings)).to all(eq({}))
        end
      end

      it "lets an active admin through" do
        put_on_plan(workspace, "team") if path.include?("figma") # Studio's plan
        join(role: :admin)
        connect(path)

        call(method, path, params)

        expect(response).to have_http_status(:ok).or have_http_status(:created)
      end
    end
  end

  it "covers every workspace-scoped integration route" do
    routed = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      next unless path.start_with?("/v1/workspaces/:workspace_id/integrations")
      next if route.defaults[:action] == "callback"

      "#{route.verb} #{path.delete_prefix("/v1/workspaces/:workspace_id/")}"
    end
    listed = IntegrationMembershipSpec::ACTIONS.map { |method, path| "#{method.upcase} #{path.sub("/c1/", "/:conversation_id/")}" }

    expect(listed).to match_array(routed)
  end

  describe "a teammate's shared Slack connection" do
    let!(:slack) { create(:integration, workspace: workspace, user: workspace.owner, platform: "slack") }

    it "survives a disconnect from an inactive member" do
      join(status: :inactive)

      call(:delete, "integrations/slack/disconnect")

      expect(response).to have_http_status(:forbidden)
      expect(slack.reload).to be_status_active
    end

    it "survives a disconnect made with an inactive member's API key" do
      join(status: :inactive)
      plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
        p.assign_attributes(name: "Team", price_per_user_cents: 2900, active: true, features: [], limits: {})
      end
      WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                    user_count: 1, price_per_user_cents: 2900)
      token = ApiKey.generate_for(user, name: "MCP").fetch(:token)

      call(:delete, "integrations/slack/disconnect", headers: { "X-API-Key" => token })

      expect(response).to have_http_status(:forbidden)
      expect(slack.reload).to be_status_active
    end

    it "is not found by someone removed from the workspace" do
      call(:delete, "integrations/slack/disconnect")

      expect(response).to have_http_status(:not_found)
      expect(slack.reload).to be_status_active
    end
  end

  # The provider redirects the browser here without a signed-in user, so the
  # member named in the state is the one who must still be active.
  describe "OAuth callbacks" do
    def start_sign_in(platform)
      state = nil
      service = IntegrationMembershipSpec::OAUTH_SERVICES.fetch(platform).constantize
      oauth = instance_double(service)
      allow(oauth).to receive(:authorization_url) do |**args|
        state = args.fetch(:state)
        "https://provider.test/authorize"
      end
      allow(service).to receive(:new).and_return(oauth)
      allow(service).to receive(:generate_code_verifier).and_return("verifier") if platform == "twitter"

      call(:get, "integrations/#{platform}/authorize")
      [oauth, state]
    end

    IntegrationMembershipSpec::OAUTH_SERVICES.each_key do |platform|
      %i[inactive pending].each do |status|
        it "refuses a #{platform} sign-in once its member is #{status}" do
          membership = join
          oauth, state = start_sign_in(platform)
          membership.update!(status: status)
          allow(oauth).to receive(:exchange_code)

          get "/v1/integrations/#{platform}/callback", params: { code: "c", state: state }

          expect(response.location).to include("status=error", "not+active")
          expect(oauth).not_to have_received(:exchange_code)
          expect(workspace.integrations).to be_empty
        end
      end

      it "refuses a #{platform} sign-in once its member's account is suspended" do
        join
        oauth, state = start_sign_in(platform)
        user.update!(disabled_at: Time.current)
        allow(oauth).to receive(:exchange_code)

        get "/v1/integrations/#{platform}/callback", params: { code: "c", state: state }

        expect(response.location).to include("status=error", "suspended")
        expect(oauth).not_to have_received(:exchange_code)
        expect(workspace.integrations).to be_empty
      end
    end

    it "connects LinkedIn for an active member without a signed-in user" do
      join
      oauth, state = start_sign_in("linkedin")
      allow(oauth).to receive(:exchange_code).and_return(access_token: "a", scope: "openid")
      allow(Linkedin::ProfileService).to receive(:new)
        .and_return(instance_double(Linkedin::ProfileService, fetch_profile: { id: "1" }))

      get "/v1/integrations/linkedin/callback", params: { code: "c", state: state }

      expect(response.location).to include("status=connected")
      expect(workspace.integrations.sole).to have_attributes(platform: "linkedin", user: user, status: "active")
    end

    it "connects Slack for an active member without a signed-in user" do
      join
      oauth, state = start_sign_in("slack")
      allow(oauth).to receive(:exchange_code).and_return(access_token: "a", team_id: "T1", scope: "chat:write")

      get "/v1/integrations/slack/callback", params: { code: "c", state: state }

      expect(response.location).to include("status=connected")
      expect(workspace.integrations.sole).to have_attributes(platform: "slack", user: user, status: "active")
    end
  end
end
