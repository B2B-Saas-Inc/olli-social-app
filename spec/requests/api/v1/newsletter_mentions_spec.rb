# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Newsletter LinkedIn drafts", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:token) { ApiKey.generate_for(workspace.owner, name: "Newsletter fixture").fetch(:token) }
  let(:headers) { { "Authorization" => "Bearer #{token}" } }

  let(:base) { "/v1/workspaces/#{workspace.id}" }
  let(:review_headers) { { "Authorization" => "Bearer #{review_key(workspace)}" } }
  let(:params) { { key: "linkedin", profile: "https://www.linkedin.com/in/jo-lee", name: "Jo Lee" } }

  before do
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |record|
      record.assign_attributes(name: "Team", price_per_user_cents: 2900, active: true, features: [], limits: {})
    end
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900)
  end

  def track(space)
    space.tracked_profiles.create!(added_by: space.owner, profile_type: "vip", display_name: "Jo Lee",
                                   linkedin_urn: "jo123", profile_url: "#{params[:profile]}/")
  end

  def review_key(space)
    ApiKey.generate_for(space.owner, name: "Review", newsletter_workspace_id: space.id).fetch(:token)
  end

  it "rejects unscoped keys at the newsletter destination" do
    get "/v1/newsletter_destination", headers: headers
    expect(response).to have_http_status(:forbidden)
  end

  describe "newsletter access" do
    let(:page) { create(:social_account, workspace: workspace, user: workspace.owner, account_type: "organization") }
    let(:path) { "#{base}/drafts" }
    let(:body) { { newsletter_account_id: page.id, draft: { platform: "linkedin", content: "Story" } } }

    it "issues a key that lists only the selected workspace and its page" do
      page_id = page.id
      key_params = { name: "Review", newsletter_workspace_id: workspace.id }
      post "/v1/profile/api_keys", params: key_params, headers: auth_headers_for(workspace.owner), as: :json
      expect(response).to have_http_status(:created)
      key = { "Authorization" => "Bearer #{response.parsed_body.fetch("token")}" }

      get "/v1/newsletter_destination", headers: key
      expect(response.parsed_body.dig("workspace", "id")).to eq(workspace.id)
      expect(response.parsed_body.fetch("accounts").pluck("id")).to eq([page_id])
    end

    it "rejects another workspace even when the key owner administers both" do
      other = create(:workspace)
      create(:workspace_membership, :admin, workspace: other, user: workspace.owner)
      post "/v1/workspaces/#{other.id}/drafts", params: body, headers: review_headers, as: :json
      expect(response).to have_http_status(:forbidden)
    end

    it "rejects unknown and inactive accounts" do
      post path, params: body.merge(newsletter_account_id: SecureRandom.uuid), headers: review_headers, as: :json
      expect(response).to have_http_status(:forbidden)
      page.update!(status: :inactive)
      post path, params: body, headers: review_headers, as: :json
      expect(response).to have_http_status(:forbidden)
    end

    context "with a review draft" do
      let(:review) { workspace.drafts.sole }
      let(:member_auth) { auth_headers_for(create(:workspace_membership, workspace: workspace).user) }

      before do
        post path, params: body, headers: review_headers, as: :json
      end

      it "restricts reads to the creating key rather than all workspace keys" do
        expect(response).to have_http_status(:created)
        expect(review.newsletter_account_id).to eq(page.id)
        get "#{path}/#{review.id}", headers: review_headers
        expect(response).to have_http_status(:ok)
        get "#{path}/#{review.id}", headers: { "Authorization" => "Bearer #{review_key(workspace)}" }
        expect(response).to have_http_status(:not_found)
        get path, headers: review_headers
        expect(response).to have_http_status(:forbidden)
      end

      it "forbids both the key and a member from scheduling or publishing" do
        [review_headers, member_auth].each do |auth|
          %w[schedule publish_now].each do |action|
            post "#{path}/#{review.id}/#{action}", headers: auth, as: :json
            expect(response).to have_http_status(:forbidden)
          end
        end
        expect(workspace.calendar_events).to be_empty
      end

      it "lets members edit review drafts but not private drafts" do
        patch "#{path}/#{review.id}", params: { draft: { content: "Edited" } }, headers: member_auth, as: :json
        expect(response).to have_http_status(:ok)
        expect(review.reload.content).to eq("Edited")
        ordinary = workspace.drafts.create!(user: workspace.owner, platform: "linkedin", content: "Private")
        patch "#{path}/#{ordinary.id}", params: body, headers: member_auth, as: :json
        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  if ENV["NEWSLETTER_FIXTURE_DIR"]
    require "puma"
    require "open3"

    def fixture_spaces
      other = create(:workspace)
      WorkspaceSubscription.create!(
        workspace: other, subscription_plan: workspace.workspace_subscription.subscription_plan,
        status: :active, user_count: 1, price_per_user_cents: 2900
      )
      [workspace, other]
    end

    def fixture_server(spaces)
      keys = spaces.map do |space|
        track(space)
        create(:social_account, workspace: space, user: space.owner, account_type: "organization")
        "Bearer #{review_key(space)}"
      end
      # Test-only gateway: the disposable Rails credential never leaves this process.
      gateway = lambda do |env|
        i = ["Bearer fixture0", "Bearer fixture1"].index(env["HTTP_AUTHORIZATION"])
        next [403, {}, []] unless i

        env["HTTP_AUTHORIZATION"] = keys[i]
        Rails.application.call(env)
      end
      server = Puma::Server.new(gateway)
      server.add_tcp_listener("127.0.0.1", 0)
      server.run
      server
    end

    def run_worker(port, index)
      env = {
        "PATH" => ENV.fetch("PATH"), "OLLI_FIXTURE_PORT" => port.to_s, "FIXTURE_INDEX" => index.to_s,
        "DATABASE_URL" => "postgres://postgres@postgres/article_fixture",
        "SIMPLE_RSS_TEST_DATABASE_URL" => "postgres://postgres@postgres/article_fixture",
        "ESBUILD_BINARY_PATH" => ENV.fetch("ESBUILD_BINARY_PATH")
      }
      output, status = Open3.capture2e(
        env, "node", "--import", "tsx", "--test", "tests/amplification.integration.test.ts",
        chdir: ENV.fetch("NEWSLETTER_FIXTURE_DIR"), unsetenv_others: true
      )
      expect(status.success?).to be(true), output
      output
    end

    def verify_handoff(space, output)
      draft = space.drafts.sole
      expect(draft.newsletter_account_id).to eq(space.social_accounts.sole.id)
      expect(output).to include("Saved Olli fixture draft: #{draft.id}")
      expect(draft.scheduled_for).to be_nil
      expect(space.calendar_events).to be_empty
      expect(space.mention_profiles.count).to eq(2)
      expect(Mentions::Renderer.new(space, draft.content).linkedin_commentary)
        .to include("@[EDGE Industrial Technologies](urn:li:organization:123)", "@[Jo Lee](urn:li:person:jo123)")
    end

    it "accepts the Article worker handoff over loopback without any delivery", :truncation do
      spaces = fixture_spaces
      server = fixture_server(spaces)
      begin
        spaces.each_with_index do |space, index|
          verify_handoff(space, run_worker(server.connected_ports.first, index))
        end
        expect(spaces.map { |space| space.drafts.sole.id }.uniq.length).to eq(2)
      ensure
        server.stop(true)
      end
    end
  end

  describe "a tracked LinkedIn person" do
    before do
      track(workspace)
      post "#{base}/mentions", params: params, headers: review_headers, as: :json
    end

    it "reuses the workspace mention and returns it by ID" do
      expect(response).to have_http_status(:created)
      person = response.parsed_body.fetch("data")
      expect(person).to include("name" => "Jo Lee", "kind" => "person")
      expect(person.dig("identities", "linkedin_urn")).to eq("urn:li:person:jo123")
      post "#{base}/mentions", params: params, headers: review_headers, as: :json
      expect(response.parsed_body.dig("data", "id")).to eq(person.fetch("id"))

      get "#{base}/mentions", params: { ids: person.fetch("id") }, headers: headers
      expect(response.parsed_body.fetch("data")).to eq([person])
    end

    it "saves the token and renders it only in the originating workspace" do
      person = response.parsed_body.fetch("data")
      content = "In the story: @[Jo Lee](mention:#{person.fetch("id")})."
      post "#{base}/drafts", params: { draft: { platform: "linkedin", content: content } }, headers: headers, as: :json
      expect(response).to have_http_status(:created)
      draft = workspace.drafts.find(response.parsed_body.dig("data", "id"))
      expect(draft.content).to eq(content)
      expect(Mentions::Renderer.new(workspace, draft.content).linkedin_commentary)
        .to eq("In the story: @[Jo Lee](urn:li:person:jo123).")
      expect(Mentions::Renderer.new(create(:workspace), draft.content).linkedin_commentary)
        .to eq("In the story: Jo Lee.")
    end
  end

  it "never resolves through another workspace or lets an outsider create a mention" do
    other = create(:workspace)
    track(other)
    post "#{base}/mentions", params: params, headers: review_headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.dig("error", "code")).to eq("UNPROCESSABLE_ENTITY")

    post "#{base}/mentions", params: params, headers: auth_headers_for(other.owner), as: :json
    expect(response.status).to be_in([403, 404])
    expect(workspace.mention_profiles).to be_empty
  end

  it "reuses an organization and renders its native LinkedIn tag" do
    company = { key: "linkedin", name: "Example", profile: "https://www.linkedin.com/company/123" }
    2.times do
      post "#{base}/mentions", params: company, headers: review_headers, as: :json
      expect(response).to have_http_status(:created)
    end
    profile = workspace.mention_profiles.sole
    expect(profile.kind).to eq("organization")
    expect(Mentions::Renderer.new(workspace, "@[Example](mention:#{profile.id})").linkedin_commentary)
      .to eq("@[Example](urn:li:organization:123)")
  end

  it "refuses direct URNs and non-profile paths even for an authorized key" do
    ["urn:li:person:jo123", "#{params[:profile]}/details", "https://www.linkedin.com/company/example/posts"].each do |profile|
      post "#{base}/mentions", params: params.merge(profile: profile), headers: review_headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(workspace.mention_profiles).to be_empty
  end

  it "does not rename a tracked person on conflicting evidence" do
    track(workspace)
    post "#{base}/mentions", params: params.merge(name: "Someone Else"), headers: review_headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(workspace.mention_profiles).to be_empty
  end
end
