# frozen_string_literal: true

require "rails_helper"

# Slack requests act as the member who connected Slack, so they are held to what
# the web API holds that member to.
RSpec.describe "Access checks on signed Slack requests", type: :request do
  include SlackHelpers

  let(:workspace) { create(:workspace) }
  let(:connector) { create(:user) }
  let!(:membership) { create(:workspace_membership, user: connector, workspace: workspace) }
  let!(:integration) { connect(connector, workspace) }
  let!(:draft) { create(:draft, workspace: workspace, user: connector, content: "Private draft") }
  let(:response_url) { "https://hooks.slack.test/response" }
  let!(:reply) { stub_request(:post, response_url).to_return(status: 200) }
  let!(:modal) { stub_request(:post, "https://slack.com/api/views.open").to_return(body: { ok: true }.to_json) }

  let(:member_refusal) do
    "The person who connected olli to Slack no longer has access to this olli workspace, so olli can't do that. " \
      "A workspace admin can disconnect Slack and connect it again: " \
      "https://app.test/settings?tab=integrations&workspace=#{workspace.id}"
  end
  let(:billing_refusal) do
    "This olli workspace needs an active subscription, so olli can't do that. " \
      "Update billing: https://app.test/billing?workspace=#{workspace.id}"
  end

  before do
    stub_slack_env
    create(:campaign, workspace: workspace, title: "Private campaign", status: :active)
  end

  def connect(user, workspace, **attributes)
    create(:integration, { workspace: workspace, user: user, platform: "slack", access_token: "xoxb-test",
                           platform_settings: { "team_id" => "T1" } }.merge(attributes))
  end

  def subscribe(**attributes)
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
      p.name = "Team"
      p.price_per_user_cents = 2900
      p.features = []
      p.limits = {}
    end
    WorkspaceSubscription.create!({ workspace: workspace, subscription_plan: plan, status: :active,
                                    user_count: 1, price_per_user_cents: 2900 }.merge(attributes))
  end

  def block_action(action_id)
    { type: "block_actions", team: { id: "T1" }, response_url: response_url,
      actions: [{ action_id: action_id, value: draft.id }] }
  end

  def shortcut
    { type: "shortcut", callback_id: "create_draft", team: { id: "T1" }, trigger_id: "trigger" }
  end

  def expect_ephemeral(text)
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("response_type" => "ephemeral", "text" => text)
  end

  def expect_reply(text)
    expect(response).to have_http_status(:ok)
    expect(reply.with(body: { response_type: "ephemeral", replace_original: false, text: text }.to_json))
      .to have_been_requested
  end

  shared_examples "a refused connection" do
    ["schedule Shipping on Friday", "drafts", "campaigns", "status"].each do |text|
      it "refuses /olli #{text.split.first}" do
        expect { command(text) }.not_to change(Draft, :count)

        expect_ephemeral(refusal)
      end
    end

    it "refuses the create-draft modal, showing why in the modal" do
      expect { interact(modal_submission("From the modal")) }.not_to change(Draft, :count)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("response_action" => "errors", "errors" => { "content_block" => refusal })
    end

    it "refuses to save a message as a draft, and says why" do
      expect { interact(message_action("Worth posting", response_url: response_url)) }.not_to change(Draft, :count)

      expect_reply(refusal)
    end

    it "opens a notice in place of the create-draft form" do
      interact(shortcut)

      expect(response).to have_http_status(:ok)
      expect(modal.with { |request| JSON.parse(request.body).dig("view", "blocks", 0, "text", "text") == refusal })
        .to have_been_requested
      expect(modal.with { |request| request.body.include?("schedule_post_modal") }).not_to have_been_requested
    end

    %w[approve_post reject_post].each do |action_id|
      it "refuses #{action_id}, and says why" do
        interact(block_action(action_id))

        expect_reply(refusal)
      end
    end

    it "still answers /olli help" do
      command("help")

      expect(response.parsed_body.dig("blocks", 0, "text", "text")).to eq("*olli Commands*")
    end
  end

  {
    "inactive" => -> { membership.update!(status: :inactive) },
    "pending" => -> { membership.update!(status: :pending) },
    "gone" => -> { membership.destroy! },
    "inactive, even for a superadmin" => lambda {
      connector.update!(superadmin: true)
      membership.update!(status: :inactive)
    },
    "held by a disabled account" => -> { connector.update!(disabled_at: Time.current) }
  }.each do |state, change|
    context "when the connecting member's membership is #{state}" do
      let(:refusal) { member_refusal }

      before { instance_exec(&change) }

      it_behaves_like "a refused connection"
    end
  end

  {
    "canceled" => { status: :canceled },
    "unpaid" => { status: :unpaid },
    "incomplete" => { status: :incomplete },
    "trialing past its end date" => { status: :trialing, trial_ends_at: 1.day.ago }
  }.each do |state, attributes|
    context "when the subscription is #{state}" do
      let(:refusal) { billing_refusal }

      before { subscribe(**attributes) }

      it_behaves_like "a refused connection"
    end
  end

  {
    "has no subscription record" => nil,
    "is active" => { status: :active },
    "is past due while Stripe retries the payment" => { status: :past_due },
    "is trialing before its end date" => { status: :trialing, trial_ends_at: 1.day.from_now },
    "is canceled under a manual override" => { status: :canceled, manual_override: true }
  }.each do |state, attributes|
    context "when the member is active and the workspace #{state}" do
      before { subscribe(**attributes) if attributes }

      it "creates a draft" do
        expect { command("schedule Shipping on Friday") }.to change(Draft, :count).by(1)
      end

      it "lists drafts" do
        command("drafts")

        expect(response.body).to include("Private draft")
      end

      it "saves a message as a draft" do
        expect { interact(message_action("Worth posting", response_url: response_url)) }.to change(Draft, :count).by(1)
      end

      it "opens the create-draft form" do
        interact(shortcut)

        expect(modal.with { |request| request.body.include?("schedule_post_modal") }).to have_been_requested
      end

      it "takes an approval without a refusal" do
        interact(block_action("approve_post"))

        expect(response).to have_http_status(:ok)
        expect(reply).not_to have_been_requested
      end
    end
  end

  context "when the refusal cannot be delivered" do
    before { membership.update!(status: :inactive) }

    it "answers a message action when the response URL times out" do
      stub_request(:post, response_url).to_timeout

      interact(message_action("Worth posting", response_url: response_url))

      expect(response).to have_http_status(:ok)
      expect(Draft.count).to eq(1)
    end

    it "answers a message action that has no response URL" do
      interact(message_action("Worth posting", response_url: nil))

      expect(response).to have_http_status(:ok)
      expect(Draft.count).to eq(1)
    end

    {
      "Slack refuses the notice" => ->(stub) { stub.to_return(body: { ok: false, error: "expired_trigger_id" }.to_json) },
      "Slack cannot be reached" => ->(stub) { stub.to_timeout },
      "Slack answers with something other than JSON" => ->(stub) { stub.to_return(status: 502, body: "<html>") }
    }.each do |description, failure|
      it "answers the shortcut when #{description}" do
        failure.call(stub_request(:post, "https://slack.com/api/views.open"))

        interact(shortcut)

        expect(response).to have_http_status(:ok)
      end
    end
  end

  context "when another member of the workspace has also connected the Slack team" do
    let(:colleague) { create(:user) }

    before do
      create(:workspace_membership, user: colleague, workspace: workspace)
      connect(colleague, workspace, connected_at: 1.day.from_now)
      integration.update!(connected_at: 1.day.ago)
    end

    it "acts as the first to connect while they have access" do
      command("schedule Shipping on Friday")

      expect(Draft.order(:created_at).last.user).to eq(connector)
    end

    it "acts as the colleague once the first to connect loses access" do
      membership.update!(status: :inactive)

      command("schedule Shipping on Friday")

      expect(Draft.order(:created_at).last.user).to eq(colleague)
    end

    it "refuses when neither has access" do
      workspace.workspace_memberships.where(user: [connector, colleague]).update_all(status: :inactive)

      command("drafts")

      expect_ephemeral(member_refusal)
    end
  end

  # One Slack team connected to two olli workspaces: a refusal must not move the
  # request into the other one.
  it "does not act in another workspace connected to the same Slack team" do
    integration.update!(connected_at: 1.day.ago)
    other = create(:workspace)
    connect(other.owner, other, connected_at: 1.day.from_now)
    membership.update!(status: :inactive)

    expect { command("schedule Shipping on Friday") }.not_to change(Draft, :count)

    expect_ephemeral(member_refusal)
  end
end
