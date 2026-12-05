# frozen_string_literal: true

require "rails_helper"

RSpec::Matchers.define_negated_matcher :exclude, :include

RSpec.shared_context "with a team subscription" do
  def subscribe(workspace)
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
      p.name = "Team"
      p.price_per_user_cents = 2900
      p.active = true
      p.features = []
      p.limits = {}
    end
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900)
  end
end

# The avatar's tools are defined twice: in the registry the chat uses, and in the
# older AvatarTools dispatcher. Both are held to the same behaviour here.
RSpec.shared_examples "the avatar campaign purposes" do
  include_context "with a team subscription"

  let(:workspace) { create(:workspace) }
  let(:user) { workspace.owner }

  before { subscribe(workspace) }

  it "offers exactly the purposes a campaign can have" do
    expect(parameters("create_campaign").dig(:purpose, :enum)).to eq(Campaign.purposes.keys)
    expect(parameters("update_campaign").dig(:purpose, :enum)).to eq(Campaign.purposes.keys)
  end

  it "creates a campaign with every purpose it offers" do
    offered = parameters("create_campaign").dig(:purpose, :enum)

    results = offered.map { |purpose| run_tool(:create_campaign, title: purpose, purpose: purpose) }

    expect(results).to all(include(success: true))
    expect(workspace.campaigns.pluck(:purpose)).to match_array(offered)
  end
end

RSpec.shared_examples "the avatar LinkedIn reply tool" do
  include_context "with every module on"
  include_context "with an assistant chat"
  include_context "with a team subscription"

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:teammate) { member_of(workspace) }
  let(:thread) { "2-YWJjZA==" }
  let(:endpoint) { "https://api.linkedin.com/rest/messaging/conversations/#{thread}/events" }
  let!(:subscription) { subscribe(workspace) }

  before { connect_linkedin(teammate, "grace-token") }

  def connect_linkedin(owner, token)
    create(:integration, workspace: workspace, user: owner, platform: "linkedin", access_token: token)
  end

  def reply(**args)
    run_tool(:reply_to_linkedin_conversation, conversation_id: thread, message: "Thanks!", **args)
  end

  def accept_messages(token: "ada-token")
    stub_request(:post, endpoint).with(headers: { "Authorization" => "Bearer #{token}" })
                                 .to_return(status: 201, body: "")
  end

  def expect_nothing_sent
    expect(a_request(:any, /linkedin/)).not_to have_been_made
  end

  def expect_refused(result, message)
    expect(result).to include(success: false, error: include(message))
    expect(publishing.preview_notice).to be_nil
    expect_nothing_sent
  end

  context "with the user's own LinkedIn connection" do
    let!(:mine) { connect_linkedin(user, "ada-token") }

    it "sends nothing before the user has seen the message and confirmed it" do
      result = reply

      expect(result).to include(success: true, sent: false, confirmation_required: true,
                                preview: { content: "Thanks!" })
      expect(show_preview).to include("Not sent yet", "Thanks!", thread, "Reply **confirm** to send it")
      expect_nothing_sent
    end

    it "sends it once, from that connection, when they do" do
      sent = accept_messages
      reply
      show_preview

      expect(confirm("confirm")).to include(success: true, sent: true)
      expect(confirm("confirm")).to include(success: false)
      expect(sent).to have_been_requested.once
    end

    it "does not send in the turn that prepared it" do
      reply

      expect(run_tool(:confirm_publish)).to include(success: false, error: include("has not seen"))
      expect_nothing_sent
    end

    it "does not send on an answer that is not a confirmation" do
      reply
      show_preview

      expect(confirm("make it warmer")).to include(success: false)
      expect_nothing_sent
    end

    it "keeps only the latest wording for one conversation" do
      sent = accept_messages
      reply
      reply(message: "Thank you!")

      expect(show_preview).to include("Thank you!").and(exclude("Thanks!"))
      confirm("confirm")

      expect(sent.with(body: /Thank you!/)).to have_been_requested.once
    end

    it "shows a post prepared in the same turn beside it, and says both are waiting" do
      create(:social_account, workspace: workspace, user: user, name: "Ada")
      reply
      run_tool(:linkedin_direct_post, content: "Shipping notes")

      expect(show_preview).to include("will be posted or sent", "Thanks!", "Shipping notes")
      expect_nothing_sent
    end

    it "checks the plan again when sending" do
      reply
      show_preview
      subscription.destroy!
      workspace.reload

      expect(confirm("confirm")).to include(success: false, error: include("not available"))
      expect_nothing_sent
    end

    it "does not send once the connection is gone" do
      reply
      show_preview
      mine.update!(status: :inactive)

      expect(confirm("confirm")).to include(success: false, error: include("your own LinkedIn account"))
      expect_nothing_sent
    end

    it "needs a plan with LinkedIn messaging" do
      subscription.destroy!
      workspace.reload

      expect_refused(reply, "not available")
    end

    it "stays closed while the social inbox module is off" do
      FeatureFlagOverride.create!(workspace: workspace, flag_name: "social_inbox", enabled: false)

      expect_refused(reply, "not enabled")
    end

    it "needs an active membership" do
      user.workspace_memberships.find_by!(workspace: workspace).update!(status: :inactive)

      expect_refused(reply, "not an active member")
    end

    it "refuses an id that would change where the request goes" do
      expect_refused(reply(conversation_id: "../../posts?x="), "not a LinkedIn conversation ID")
    end

    it "does not prepare an empty message" do
      expect_refused(reply(message: " "), "needs some text")
    end

    it "prepares nothing without a chat conversation to confirm in" do
      result = Ai::SocialPublishing.new(workspace: workspace, user: user)
                                   .prepare_reply(conversation_id: thread, message: "Thanks!")

      expect(result).to include(success: false, error: include("needs a chat conversation"))
      expect_nothing_sent
    end

    it "reports what LinkedIn refused" do
      stub_request(:post, endpoint).to_return(status: 403, body: { message: "Not enough permissions" }.to_json)
      reply
      show_preview

      expect(confirm("confirm")).to include(success: false, error: include("403", "Not enough permissions"))
    end

    it "does not claim success, or invite a blind retry, when LinkedIn does not answer" do
      stub_request(:post, endpoint).to_timeout
      reply
      show_preview

      expect(confirm("confirm")).to include(success: false, error: start_with("LinkedIn did not answer"))
    end
  end

  it "never borrows a teammate's connection" do
    expect_refused(reply, "Connect your own LinkedIn account")
  end
end

RSpec.describe Ai::AvatarToolRegistry do
  it_behaves_like "the avatar campaign purposes" do
    def run_tool(name, **args)
      described_class.registry_for(user: user, workspace: workspace).find(name).call(args)
    end

    def parameters(name)
      described_class.schema_definitions.pluck(:function).find { |f| f[:name].to_s == name }.dig(:parameters, :properties)
    end
  end

  it_behaves_like "the avatar LinkedIn reply tool" do
    def run_tool(name, **args)
      described_class.registry_for(user: user, workspace: workspace, conversation: conversation, turn: turn)
                     .find(name).call(args)
    end
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar campaign purposes" do
      def run_tool(name, **args)
        described_class.new(user: user, workspace: workspace).execute(name.to_s, args.stringify_keys)
      end

      def parameters(name)
        described_class.new(user: user, workspace: workspace).tool_definitions
                       .find { |d| d[:name] == name }.dig(:parameters, :properties)
      end
    end

    it_behaves_like "the avatar LinkedIn reply tool" do
      def run_tool(name, **args)
        described_class.new(user: user, workspace: workspace, conversation: conversation, turn: turn)
                       .execute(name.to_s, args.stringify_keys)
      end
    end
  end
end
