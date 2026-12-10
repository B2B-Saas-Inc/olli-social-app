# frozen_string_literal: true

require "rails_helper"

# The Amplify button on an amplification message in Slack: the clicker is
# matched to an olli member by email, sees what their own accounts can do, and
# nothing is sent until they submit.
RSpec.describe "Amplifying from Slack", type: :request do
  include ActiveJob::TestHelper
  include SlackHelpers

  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:me) do
    create(:user, email: "me@acme.test").tap do |user|
      create(:workspace_membership, user: user, workspace: workspace, role: :member, status: :active)
    end
  end
  let(:post_record) do
    AmplificationPost.create!(workspace: workspace, submitted_by: workspace.owner, platform: "linkedin", original_post_id: "urn:li:share:1",
                              content_preview: "Our launch", suggested_comment: "Congrats team!",
                              live_links: [{ platform: "linkedin", name: "Owner", url: "https://www.linkedin.com/feed/update/urn:li:share:1/",
                                             id: "urn:li:share:1" }])
  end
  let(:views_open) { stub_request(:post, "https://slack.com/api/views.open").to_return(body: '{"ok":true}') }

  before do
    stub_slack_env
    Rails.cache.clear
    create(:integration, workspace: workspace, user: workspace.owner, platform: "slack", platform_settings: { "team_id" => "T1" })
    create(:social_account, workspace: workspace, user: me, platform_name: "linkedin", external_id: "me1")
      .integration.update!(scopes: %w[w_member_social w_member_social_feed])
    stub_request(:get, "https://slack.com/api/users.info?user=U9")
      .to_return(body: { ok: true, user: { id: "U9", profile: { email: "Me@acme.test" } } }.to_json)
    views_open
  end

  def lookup_returns(slack_id)
    stub_request(:get, "https://slack.com/api/users.lookupByEmail?email=me@acme.test")
      .to_return(body: { ok: true, user: { id: slack_id } }.to_json)
  end

  def click(user_id: "U9", team: { id: "T1" })
    interact({ type: "block_actions", team: team, user: { id: user_id, team_id: "T1" }, trigger_id: "trig", channel: { id: "C1" },
               actions: [{ action_id: "amplify_open", value: post_record.id }] })
  end

  def submit(values)
    interact({ type: "view_submission", team: { id: "T1" }, user: { id: "U9" },
               view: { callback_id: "amplify_actions", private_metadata: { post_id: post_record.id }.to_json, state: { values: values } } })
  end

  def opened_view
    body = nil
    expect(views_open.with { |request| body = JSON.parse(request.body) }).to have_been_requested
    body.fetch("view")
  end

  it "opens a form with what my own accounts can do, and sends nothing yet" do
    lookup_returns("U9")

    click

    view = opened_view
    expect(view["callback_id"]).to eq("amplify_actions")
    linkedin = view["blocks"].find { |b| b["block_id"] == "net_linkedin" }
    expect(linkedin.dig("element", "options").pluck("value")).to eq(%w[repost like comment self_report])
    comment = view["blocks"].find { |b| b["block_id"] == "amplify_comment" }
    expect(comment.dig("element", "initial_value")).to eq("Congrats team!")
    expect(AmplificationAction.count).to eq(0)
  end

  it "accepts an org-wide install's payload without a team" do
    lookup_returns("U9")

    click(team: nil)

    expect(opened_view["callback_id"]).to eq("amplify_actions")
  end

  it "maps no one when the email belongs to a different Slack user" do
    lookup_returns("U_SOMEONE_ELSE")

    click

    expect(opened_view.dig("blocks", 0, "text", "text")).to match(/could not match your Slack account/)
  end

  it "sends what I ticked through my account, marked as from Slack" do
    lookup_returns("U9")

    expect do
      submit("net_linkedin" => { "kinds" => { "selected_options" => [{ "value" => "repost" }, { "value" => "comment" }] } },
             "amplify_comment" => { "text" => { "value" => " Proud of this " } })
    end.to have_enqueued_job(DeliverAmplificationActionJob).twice

    expect(response.parsed_body["response_action"]).to eq("update")
    expect(response.parsed_body.dig("view", "blocks", 0, "text", "text")).to include("LinkedIn: Reshare as me sent")
    expect(AmplificationAction.where(user: me).pluck(:kind, :source, :body))
      .to contain_exactly(["repost", "slack", nil], ["comment", "slack", "Proud of this"])
  end

  it "asks for a comment before sending one" do
    lookup_returns("U9")

    submit("net_linkedin" => { "kinds" => { "selected_options" => [{ "value" => "comment" }] } })

    expect(response.parsed_body).to eq("response_action" => "errors", "errors" => { "amplify_comment" => "Write a comment, or untick Comment." })
    expect(AmplificationAction.count).to eq(0)
  end

  it "records a self-report from Slack" do
    lookup_returns("U9")

    submit("net_linkedin" => { "kinds" => { "selected_options" => [{ "value" => "self_report" }] } })

    expect(AmplificationAction.sole).to have_attributes(status: "self_reported", source: "slack", user_id: me.id)
  end

  it "refuses when the Amplify module is off" do
    lookup_returns("U9")
    allow(FeatureFlagService).to receive(:evaluate).and_return(Api::V1::PlanFeaturesController::MODULE_FLAGS.index_with(true)
                                                                 .merge("amplify" => false))

    submit("net_linkedin" => { "kinds" => { "selected_options" => [{ "value" => "repost" }] } })

    expect(response.parsed_body.dig("view", "blocks", 0, "text", "text")).to match(/not available to you/)
    expect(AmplificationAction.count).to eq(0)
  end
end
