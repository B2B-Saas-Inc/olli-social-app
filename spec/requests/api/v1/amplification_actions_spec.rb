# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Amplification actions", type: :request do
  include ActiveJob::TestHelper

  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:submitter) { member_of(workspace) }
  let(:me) { member_of(workspace) }
  let(:links) do
    [{ "platform" => "linkedin", "name" => "Sam", "url" => "https://www.linkedin.com/feed/update/urn:li:share:1/", "id" => "urn:li:share:1" },
     { "platform" => "twitter", "name" => "Sam", "url" => "https://x.com/sam/status/1800", "id" => "1800" },
     { "platform" => "facebook", "name" => "Acme", "url" => "https://facebook.com/acme/posts/9", "id" => "9_9" }]
  end
  let(:amplified) do
    AmplificationPost.create!(workspace: workspace, submitted_by: submitter, platform: "linkedin", original_post_id: "urn:li:share:1",
                              content_preview: "We shipped verified amplification", live_links: links)
  end
  let!(:linkedin) do
    create(:social_account, workspace: workspace, user: me, platform_name: "linkedin", external_id: "me1").tap do |account|
      account.integration.update!(scopes: %w[w_member_social])
    end
  end
  let(:base) { "/v1/workspaces/#{workspace.slug}/amplification_posts/#{amplified.id}" }

  def options_for(user)
    get "/v1/workspaces/#{workspace.slug}/amplification_posts/#{amplified.id}", headers: auth_headers_for(user)
    response.parsed_body.dig("data", "attributes", "my_options").index_by { |o| o["platform"] }
  end

  it "lists what I can do on each network, and why not where I cannot" do
    options = options_for(me)

    linkedin_actions = options["linkedin"]["actions"].index_by { |a| a["kind"] }
    expect(linkedin_actions["repost"]).to include("available" => true, "reason" => nil)
    expect(linkedin_actions["like"]).to include("available" => false, "reason" => /Reconnect LinkedIn/, "fix_in_settings" => true)
    expect(options["twitter"]["actions"].first).to include("kind" => "repost", "available" => false, "reason" => /Connect your X/)
    expect(options["facebook"]).to include("actions" => [], "self_report" => true)
    expect(options.values.flat_map(&:keys)).not_to include("account_id")
  end

  it "queues a reshare through my own account and answers 202" do
    expect do
      post "#{base}/actions", params: { platform: "linkedin", kind: "repost" }, headers: auth_headers_for(me), as: :json
    end.to have_enqueued_job(DeliverAmplificationActionJob)

    expect(response).to have_http_status(:accepted)
    expect(response.parsed_body["data"]).to include("platform" => "linkedin", "kind" => "repost", "status" => "pending", "source" => "web")
    action = AmplificationAction.sole
    expect(action).to have_attributes(user_id: me.id, social_account_id: linkedin.id, target_post_id: "urn:li:share:1")
  end

  it "shows my action, and later its proof, on the post" do
    post "#{base}/actions", params: { platform: "linkedin", kind: "repost" }, headers: auth_headers_for(me), as: :json
    AmplificationAction.sole.update!(status: "verified", proof_id: "urn:li:share:2", verified_at: Time.current)

    get base, headers: auth_headers_for(me)
    attributes = response.parsed_body.dig("data", "attributes")
    expect(attributes["my_actions"].sole).to include("status" => "verified", "proof_id" => "urn:li:share:2")
    expect(attributes["verified_action_count"]).to eq(1)
    expect(attributes["participants"].sole).to include("id" => me.id, "verification" => "verified")

    get base, headers: auth_headers_for(submitter)
    expect(response.parsed_body.dig("data", "attributes", "my_actions")).to eq([])
  end

  it "refuses what my account cannot do, and sends nothing" do
    expect do
      post "#{base}/actions", params: { platform: "linkedin", kind: "like" }, headers: auth_headers_for(me), as: :json
    end.not_to have_enqueued_job

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "message")).to match(/Reconnect LinkedIn/)
    expect(AmplificationAction.count).to eq(0)
  end

  it "refuses a network the post was not shared on, and a comment without words" do
    post "#{base}/actions", params: { platform: "bluesky", kind: "like" }, headers: auth_headers_for(me), as: :json
    expect(response.parsed_body.dig("error", "message")).to eq("This post was not shared on that network.")

    linkedin.integration.update!(scopes: %w[w_member_social w_member_social_feed])
    post "#{base}/actions", params: { platform: "linkedin", kind: "comment", body: "  " }, headers: auth_headers_for(me), as: :json
    expect(response.parsed_body.dig("error", "message")).to eq("Write a comment first.")
  end

  it "never acts with someone else's account" do
    teammate = member_of(workspace)

    post "#{base}/actions", params: { platform: "linkedin", kind: "repost" }, headers: auth_headers_for(teammate), as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(AmplificationAction.count).to eq(0)
  end

  it "says when the post is my own on that network" do
    links[0]["account_id"] = linkedin.id
    amplified.update!(live_links: links)

    post "#{base}/actions", params: { platform: "linkedin", kind: "repost" }, headers: auth_headers_for(me), as: :json

    expect(response.parsed_body.dig("error", "message")).to eq("This is your own post.")
  end

  it "records a share I made by hand as self-reported, once, for 1 point" do
    2.times do
      post "#{base}/actions/self_report", params: { platform: "facebook" }, headers: auth_headers_for(me), as: :json
    end
    post "#{base}/actions/self_report", params: { platform: "linkedin" }, headers: auth_headers_for(me), as: :json

    expect(response).to have_http_status(:created)
    expect(AmplificationAction.where(user: me).pluck(:platform, :status))
      .to contain_exactly(%w[facebook self_reported], %w[linkedin self_reported])
    expect(UserPointBalance.find_by(user: me, workspace: workspace).total_earned).to eq(1)
    expect(amplified.amplification_participants.pluck(:user_id)).to eq([me.id])
  end

  it "suggests a comment without sending anything" do
    allow_any_instance_of(Ai::ContentGenerationService).to receive(:suggest_comment) # rubocop:disable RSpec/AnyInstance
      .with(hash_including(platform: "linkedin", workspace: workspace, user: me))
      .and_return(content: "Proud of this team.")

    post "#{base}/actions/suggest_comment", params: { platform: "linkedin" }, headers: auth_headers_for(me), as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig("data", "content")).to eq("Proud of this team.")
    expect(AmplificationAction.count).to eq(0)
  end

  it "is closed when the Amplify module is off" do
    allow(FeatureFlagService).to receive(:evaluate).and_return(Api::V1::PlanFeaturesController::MODULE_FLAGS.index_with(true)
                                                                 .merge("amplify" => false))

    post "#{base}/actions", params: { platform: "linkedin", kind: "repost" }, headers: auth_headers_for(me), as: :json

    expect(response).to have_http_status(:not_found)
    expect(AmplificationAction.count).to eq(0)
  end

  it "cannot reach another workspace's post" do
    other = create(:workspace)
    member_of(other).then do |outsider|
      post "#{base}/actions", params: { platform: "linkedin", kind: "repost" }, headers: auth_headers_for(outsider), as: :json
    end

    expect(response.status).to be_in([403, 404])
    expect(AmplificationAction.count).to eq(0)
  end
end
