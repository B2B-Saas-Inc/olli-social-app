# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::XAccess do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:integration) { twitter_connection(workspace, user: user, token_expires_at: 1.hour.from_now) }
  let(:account) { integration.social_accounts.first }

  before { stub_twitter_env }

  it "leaves X out of the Free plan and includes it in Team and Custom" do
    expect(described_class.allowed?(workspace)).to be(false)
    expect(PlanFeatureService.new(workspace).features[:x_publishing]).to be(false)

    %w[team custom].each do |slug|
      other = create(:workspace)
      put_on_plan(other, slug)
      expect(described_class.allowed?(other.reload)).to be(true)
    end
  end

  it "refuses a workspace that is not there" do
    expect(described_class.allowed?(nil)).to be(false)
  end

  describe "calls to X" do
    it "makes none for a workspace on the Free plan" do
      tweet = stub_request(:post, "https://api.x.com/2/tweets")

      expect { Twitter::ApiClient.new(integration).post("tweets", body: { text: "Hello" }) }
        .to raise_error(Social::XAccess::PlanRequiredError, described_class::MESSAGE)
      expect(tweet).not_to have_been_requested
    end

    it "fails a Free workspace's X post with the upgrade message, without calling X" do
      put_on_plan(workspace, "team")
      event = create(:calendar_event, workspace: workspace, user: user, platform: "twitter",
                                      social_account: account, content: "Hello", status: :publishing)
      workspace.workspace_subscription.destroy!
      tweet = stub_request(:post, "https://api.x.com/2/tweets")

      Social::Publisher.new(event.reload).call

      expect(event.reload).to have_attributes(status: "failed", publish_error: described_class::MESSAGE)
      expect(tweet).not_to have_been_requested
    end

    it "makes them for a workspace on the Team plan" do
      put_on_plan(workspace, "team")
      tweet = stub_request(:post, "https://api.x.com/2/tweets").to_return(body: { data: { id: "1" } }.to_json)

      Twitter::ApiClient.new(integration.reload).post("tweets", body: { text: "Hello" })

      expect(tweet).to have_been_requested.once
    end
  end

  describe "planning an X post" do
    def plan_post(**attributes)
      build(:calendar_event, workspace: workspace, user: user, platform: "twitter",
                             social_account: account, content: "Hello", **attributes)
    end

    it "is refused on the Free plan with the upgrade message" do
      event = plan_post

      expect(event).not_to be_valid
      expect(event.errors[:base]).to include(described_class::MESSAGE)
    end

    it "is allowed on the Team plan" do
      put_on_plan(workspace, "team")

      expect(plan_post).to be_valid
    end

    it "still lets a workspace that left the Team plan edit and fail its existing X posts" do
      put_on_plan(workspace, "team")
      event = plan_post.tap(&:save!)
      workspace.workspace_subscription.destroy!
      event = CalendarEvent.find(event.id)

      expect(event.update(content: "Edited", status: :failed)).to be(true)
    end

    it "refuses moving a post to X on the Free plan" do
      linkedin = create(:social_account, workspace: workspace, user: user)
      event = create(:calendar_event, workspace: workspace, user: user, social_account: linkedin, content: "Hello")

      expect(event.update(social_account: account, platform: "twitter")).to be(false)
      expect(event.errors[:base]).to include(described_class::MESSAGE)
    end
  end

  describe "the company X inbox" do
    it "does not read X for a workspace on the Free plan" do
      box = instance_double(CompanyMailbox, platform: "twitter", workspace: workspace, retry_at: nil)
      allow(CompanyMailbox).to receive(:find_by).with(id: 7).and_return(box)
      allow(box).to receive(:adapter)

      CompanyInboxSyncJob.perform_now(7)

      expect(box).not_to have_received(:adapter)
    end
  end
end
