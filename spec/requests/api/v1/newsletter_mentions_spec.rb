# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Newsletter LinkedIn drafts", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:token) { ApiKey.generate_for(workspace.owner, name: "Newsletter fixture").fetch(:token) }
  let(:headers) { { "Authorization" => "Bearer #{token}" } }

  before do
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |record|
      record.assign_attributes(name: "Team", price_per_user_cents: 2900, active: true, features: [], limits: {})
    end
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900)
  end
  let(:base) { "/v1/workspaces/#{workspace.id}" }
  let(:review_headers) { { "Authorization" => "Bearer #{review_key(workspace)}" } }
  let(:params) { { key: "linkedin", profile: "https://www.linkedin.com/in/jo-lee", name: "Jo Lee" } }

  def track(space)
    space.tracked_profiles.create!(added_by: space.owner, profile_type: "vip", display_name: "Jo Lee",
                                   linkedin_urn: "jo123", profile_url: "#{params[:profile]}/")
  end

  def review_key(space)
    ApiKey.generate_for(space.owner, name: "Review", newsletter_workspace_id: space.id).fetch(:token)
  end

  it "limits a scoped key to its page and own drafts, and lets a member edit only review drafts" do
    get "/v1/newsletter_destination", headers: headers
    expect(response).to have_http_status(:forbidden)
    page = create(:social_account, workspace: workspace, user: workspace.owner, account_type: "organization")
    post "/v1/profile/api_keys", params: { name: "Review", newsletter_workspace_id: workspace.id },
         headers: auth_headers_for(workspace.owner), as: :json
    expect(response).to have_http_status(:created)
    key = { "Authorization" => "Bearer #{response.parsed_body.fetch('token')}" }
    get "/v1/newsletter_destination", headers: key
    expect(response.parsed_body.dig("workspace", "id")).to eq(workspace.id)
    expect(response.parsed_body.fetch("accounts").pluck("id")).to eq([page.id])
    other = create(:workspace)
    create(:workspace_membership, :admin, workspace: other, user: workspace.owner)
    path = "/v1/workspaces/#{workspace.id}/drafts"
    body = { newsletter_account_id: page.id, draft: { platform: "linkedin", content: "Story" } }
    post "/v1/workspaces/#{other.id}/drafts", params: body, headers: key, as: :json
    expect(response).to have_http_status(:forbidden)
    post path, params: body.merge(newsletter_account_id: SecureRandom.uuid), headers: key, as: :json
    expect(response).to have_http_status(:forbidden)
    post path, params: body, headers: key, as: :json
    expect(response).to have_http_status(:created)
    review = workspace.drafts.sole
    expect(review.newsletter_account_id).to eq(page.id)
    member = create(:workspace_membership, workspace: workspace).user
    member_auth = auth_headers_for(member)
    get "#{path}/#{review.id}", headers: key
    expect(response).to have_http_status(:ok)
    get "#{path}/#{review.id}", headers: { "Authorization" => "Bearer #{review_key(workspace)}" }
    expect(response).to have_http_status(:not_found)
    [key, member_auth].each do |auth|
      %w[schedule publish_now].each do |action|
        post "#{path}/#{review.id}/#{action}", headers: auth, as: :json
        expect(response).to have_http_status(:forbidden)
      end
    end
    get path, headers: key
    expect(response).to have_http_status(:forbidden)
    patch "#{path}/#{review.id}", params: { draft: { content: "Edited" } }, headers: member_auth, as: :json
    expect(response).to have_http_status(:ok)
    expect(review.reload.content).to eq("Edited")
    ordinary = workspace.drafts.create!(user: workspace.owner, platform: "linkedin", content: "Private")
    patch "#{path}/#{ordinary.id}", params: body, headers: member_auth, as: :json
    expect(response).to have_http_status(:forbidden)
    page.update!(status: :inactive)
    post path, params: body, headers: key, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(workspace.calendar_events).to be_empty
  end

  if ENV["NEWSLETTER_FIXTURE_DIR"]
    it "accepts the Article worker handoff over loopback without any delivery", :truncation do
      require "puma"
      require "open3"
      other = create(:workspace)
      WorkspaceSubscription.create!(workspace: other, subscription_plan: workspace.workspace_subscription.subscription_plan,
                                    status: :active, user_count: 1, price_per_user_cents: 2900)
      spaces = [workspace, other]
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
      begin
        env = { "PATH" => ENV.fetch("PATH"), "OLLI_FIXTURE_PORT" => server.connected_ports.first.to_s,
                "DATABASE_URL" => "postgres://postgres@postgres/article_fixture",
                "SIMPLE_RSS_TEST_DATABASE_URL" => "postgres://postgres@postgres/article_fixture",
                "ESBUILD_BINARY_PATH" => ENV.fetch("ESBUILD_BINARY_PATH") }
        spaces.each_with_index do |space, index|
        env["FIXTURE_INDEX"] = index.to_s
        output, status = Open3.capture2e(env, "node", "--import", "tsx", "--test",
                                        "tests/amplification.integration.test.ts",
                                        chdir: ENV.fetch("NEWSLETTER_FIXTURE_DIR"), unsetenv_others: true)
        expect(status.success?).to be(true), output
        draft = space.drafts.sole
        expect(draft.newsletter_account_id).to eq(space.social_accounts.sole.id)
        expect(output).to include("Saved Olli fixture draft: #{draft.id}")
        expect(draft.scheduled_for).to be_nil
        expect(space.calendar_events).to be_empty
        expect(space.mention_profiles.count).to eq(2)
        expect(Mentions::Renderer.new(space, draft.content).linkedin_commentary)
          .to include("@[EDGE Industrial Technologies](urn:li:organization:123)", "@[Jo Lee](urn:li:person:jo123)")
        end
        expect(spaces.map { |space| space.drafts.sole.id }.uniq.length).to eq(2)
      ensure
        server.stop(true)
      end
    end
  end

  it "reuses the workspace mention and saves its token in a LinkedIn draft" do
    track(workspace)
    post "#{base}/mentions", params: params, headers: review_headers, as: :json
    expect(response).to have_http_status(:created)
    person = response.parsed_body.fetch("data")
    expect(person).to include("name" => "Jo Lee", "kind" => "person")
    expect(person.dig("identities", "linkedin_urn")).to eq("urn:li:person:jo123")

    post "#{base}/mentions", params: params, headers: review_headers, as: :json
    expect(response.parsed_body.dig("data", "id")).to eq(person.fetch("id"))
    content = "In the story: @[Jo Lee](mention:#{person.fetch('id')})."
    post "#{base}/drafts", params: { draft: { platform: "linkedin", content: content } }, headers: headers, as: :json
    expect(response).to have_http_status(:created)
    draft = workspace.drafts.find(response.parsed_body.dig("data", "id"))
    expect(draft.content).to eq(content)
    expect(Mentions::Renderer.new(workspace, draft.content).linkedin_commentary)
      .to eq("In the story: @[Jo Lee](urn:li:person:jo123).")
    expect(Mentions::Renderer.new(create(:workspace), draft.content).linkedin_commentary)
      .to eq("In the story: Jo Lee.")

    get "#{base}/mentions", params: { ids: person.fetch("id") }, headers: headers
    expect(response.parsed_body.fetch("data")).to eq([person])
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
