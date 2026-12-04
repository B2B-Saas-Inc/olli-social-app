# frozen_string_literal: true

require "rails_helper"

# Signed Slack requests name only the team, the channel and the Slack user. The
# workspaces of one owner make up an olli organization: one organization holds a
# Slack team, and it links channels to its workspaces.
RSpec.describe "Which olli workspace a Slack request acts in", type: :request do
  include SlackHelpers

  let(:owner) { create(:user) }
  let(:north) { create(:workspace, owner: owner, name: "North") }
  let(:south) { create(:workspace, owner: owner, name: "South") }
  let(:outsider) { create(:workspace, name: "Outsider") }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:response_url) { "https://hooks.slack.test/response" }
  let!(:reply) { stub_request(:post, response_url).to_return(status: 200) }

  before do
    # Built from the real cache first, so request counts do not outlive an example.
    Rack::Attack.cache
    allow(Rails).to receive(:cache).and_return(cache)
    stub_slack_env
    stub_const("ENV", ENV.to_h.merge(
                        "SLACK_CLIENT_ID" => "sid", "SLACK_CLIENT_SECRET" => "ssecret",
                        "SLACK_REDIRECT_URI" => "https://api.test/v1/integrations/slack/callback"
                      ))
  end

  def sign_in_to_slack(workspace, slack_user:, team: "T1", user: workspace.owner)
    get "/v1/workspaces/#{workspace.slug}/integrations/slack/authorize", headers: auth_headers_for(user)
    state = Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query).fetch("state")
    grant = { ok: true, access_token: "xoxb-#{workspace.slug}", scope: "chat:write", bot_user_id: "UBOT",
              team: { id: team, name: "Acme" }, authed_user: { id: slack_user } }
    stub_request(:post, "https://slack.com/api/oauth.v2.access").to_return(body: grant.to_json)
    get "/v1/integrations/slack/callback", params: { code: "c", state: state }
  end

  def saved_connection(workspace, slack_user:, **attributes)
    create(:integration, { workspace: workspace, user: workspace.owner, platform: "slack",
                           access_token: "xoxb-#{workspace.slug}",
                           platform_settings: { "team_id" => "T1", "bot_user_id" => "UBOT",
                                                "authed_user_id" => slack_user } }.merge(attributes))
  end

  def slack_command(text, channel: "C1", user: "UNORTH")
    signed_post("/v1/integrations/slack/commands",
                { command: "/olli", text: text, team_id: "T1", user_id: user, channel_id: channel })
  end

  def reply_text
    response.parsed_body["text"]
  end

  def in_channel(payload, channel)
    payload.merge(channel: { id: channel })
  end

  def stub_slack_post(method)
    stub_request(:post, "https://slack.com/api/#{method}").to_return(body: { ok: true }.to_json)
  end

  def mention(channel)
    Slack::EventService.new.process(
      "team_id" => "T1", "event" => { "type" => "app_mention", "user" => "UX", "channel" => channel, "ts" => "1" }
    )
  end

  describe "connecting a team another organization holds" do
    let(:refusal) { Slack::Team::HELD_ELSEWHERE }

    before { sign_in_to_slack(north, slack_user: "UNORTH") }

    def redirect_query
      Rack::Utils.parse_query(URI(response.location).query)
    end

    it "is refused, and Settings says why" do
      sign_in_to_slack(outsider, slack_user: "UOUT")

      expect(response.location).to start_with("https://app.test/app/#{outsider.slug}/settings?")
      expect(redirect_query).to include("status" => "error", "message" => refusal)
      expect(outsider.integrations).to be_empty
    end

    it "keeps that organization's commands out of the first one's workspace" do
      sign_in_to_slack(outsider, slack_user: "UOUT")

      slack_command("schedule From the first organization")

      expect(north.drafts.count).to eq(1)
      expect(outsider.drafts).to be_empty
    end

    it "is allowed once the first organization has disconnected" do
      north.integrations.sole.update!(status: :inactive)

      sign_in_to_slack(outsider, slack_user: "UOUT")

      expect(redirect_query).to include("status" => "connected")
      expect(outsider.integrations.sole).to be_status_active
    end

    it "does not stop the other organization connecting a different team" do
      sign_in_to_slack(outsider, slack_user: "UOUT", team: "T2")

      expect(redirect_query).to include("status" => "connected")
    end
  end

  # Saved before the rule was enforced.
  describe "two organizations already connected to one team" do
    let!(:earlier) { saved_connection(north, slack_user: "UNORTH", connected_at: 2.days.ago) }

    before { saved_connection(outsider, slack_user: "UOUT", connected_at: 1.day.ago) }

    it "acts only in the one that connected first, whoever asks" do
      expect { slack_command("schedule Whose is this", user: "UOUT") }.to change { north.drafts.count }.by(1)
      expect(outsider.drafts).to be_empty
    end

    it "keeps the first one's place when it signs in again" do
      expect { sign_in_to_slack(north, slack_user: "UNORTH") }.not_to(change { earlier.reload.connected_at })

      slack_command("schedule Still north")

      expect(north.drafts.count).to eq(1)
    end

    it "refuses the later one signing in again" do
      sign_in_to_slack(outsider, slack_user: "UOUT")

      expect(response.location).to include("status=error")
    end
  end

  describe "two workspaces of one organization on one team" do
    before do
      sign_in_to_slack(north, slack_user: "UNORTH")
      sign_in_to_slack(south, slack_user: "USOUTH")
      create(:draft, workspace: north, user: owner, content: "North only")
      create(:draft, workspace: south, user: owner, content: "South only")
    end

    let(:choices) do
      "Connected workspaces: North (`#{north.slug}`), South (`#{south.slug}`). " \
        "Link this channel with `/olli workspace <name>`."
    end
    let(:unrouted) { "olli can't tell which workspace this channel is for, so it did nothing. #{choices}" }

    def link(channel, workspace, user: "USOUTH")
      slack_command("workspace #{workspace}", channel: channel, user: user)
    end

    it "connects both" do
      expect([north, south].map { |w| w.integrations.status_active.count }).to eq([1, 1])
    end

    ["schedule Lost post", "drafts", "campaigns", "status"].each do |text|
      it "does nothing for /olli #{text.split.first} in a channel that is not linked, and says how to link" do
        expect { slack_command(text) }.not_to change(Draft, :count)

        expect(reply_text).to eq(unrouted)
      end
    end

    it "still answers /olli help, which lists the workspace command" do
      slack_command("help")

      expect(response.body).to include("/olli workspace [name]")
    end

    it "links a channel by name, and acts in that workspace there" do
      link("CSOUTH", "south")

      expect(reply_text).to start_with("This channel is now linked to South.")
      expect { slack_command("schedule For south", channel: "CSOUTH") }.to change { south.drafts.count }.by(1)

      slack_command("drafts", channel: "CSOUTH")
      expect(response.body).to include("South only")
      expect(response.body).not_to include("North only")
    end

    it "keeps each channel with its own workspace" do
      link("CNORTH", north.slug, user: "UNORTH")
      link("CSOUTH", south.slug)

      expect { slack_command("schedule For north", channel: "CNORTH") }.to change { north.drafts.count }.by(1)
      expect { slack_command("schedule For south", channel: "CSOUTH") }.to change { south.drafts.count }.by(1)
    end

    it "moves a channel when it is linked again" do
      link("C1", "South")
      link("C1", "North", user: "UNORTH")

      slack_command("drafts")

      expect(response.body).to include("North only")
      expect(SlackChannelLink.count).to eq(1)
    end

    it "shows where a channel acts and what it could be linked to" do
      link("C1", "South")

      slack_command("workspace")

      expect(reply_text).to eq("`/olli` commands in this channel act in South. #{choices}")
    end

    it "says a channel is not linked when asked there" do
      slack_command("workspace")

      expect(reply_text).to eq(unrouted)
    end

    ["UNORTH", "USTRANGER", ""].each do |slack_user|
      it "does not let Slack user #{slack_user.inspect} link a channel to a workspace they did not connect" do
        link("C1", "South", user: slack_user)

        expect(reply_text).to eq("Only someone who connected olli to Slack for South can link a channel to it.")
        expect(SlackChannelLink.count).to eq(0)
      end
    end

    it "does not link while the person who would may not act in the workspace" do
      south.workspace_memberships.find_by!(user: owner).update!(status: :inactive)

      link("C1", "South")

      expect(reply_text).to start_with("The person who connected olli to Slack no longer has access")
      expect(SlackChannelLink.count).to eq(0)
    end

    it "does not link to a workspace outside the organization" do
      link("C1", outsider.slug)

      expect(reply_text).to eq("No connected olli workspace is called `#{outsider.slug}`. #{choices}")
    end

    it "needs the short name to tell apart two workspaces with one name" do
      north.update!(name: "Acme")
      south.update!(name: "Acme")

      link("C1", "Acme")
      expect(reply_text).to start_with("No connected olli workspace is called `Acme`.")

      link("C1", south.slug)
      expect(SlackChannelLink.sole.workspace).to eq(south)
    end

    it "does nothing in a channel whose workspace has since disconnected, even with one left" do
      link("C1", "South")
      south.integrations.sole.update!(status: :inactive)

      expect { slack_command("schedule Not for north") }.not_to change(Draft, :count)
      expect(reply_text).to start_with("olli can't tell which workspace this channel is for")
    end

    it "needs no link once only one workspace is connected" do
      south.integrations.sole.update!(status: :inactive)

      expect { slack_command("schedule For north") }.to change { north.drafts.count }.by(1)
    end

    it "ignores a link left by an organization that no longer holds the team" do
      SlackChannelLink.create!(team_id: "T1", channel_id: "C1", workspace: outsider)
      south.integrations.sole.update!(status: :inactive)

      expect { slack_command("schedule For north") }.to change { north.drafts.count }.by(1)
    end

    it "removes a workspace's links when the workspace is deleted" do
      link("C1", "South")

      expect { south.destroy! }.to change(SlackChannelLink, :count).by(-1)
    end

    describe "interactions" do
      it "saves a message as a draft in the channel's workspace" do
        link("CSOUTH", "South")

        expect { interact(in_channel(message_action("Worth posting", response_url: response_url), "CSOUTH")) }
          .to change { south.drafts.count }.by(1)
      end

      it "saves nothing from a channel that is not linked, and says how to link" do
        expect { interact(in_channel(message_action("Worth posting", response_url: response_url), "C1")) }
          .not_to change(Draft, :count)

        expect(reply.with { |r| JSON.parse(r.body)["text"] == unrouted }).to have_been_requested
      end

      it "takes no approval from a channel that is not linked" do
        draft = north.drafts.sole

        interact({ type: "block_actions", team: { id: "T1" }, channel: { id: "C1" }, response_url: response_url,
                   actions: [{ action_id: "approve_post", value: draft.id }] })

        expect(reply.with { |r| JSON.parse(r.body)["text"] == unrouted }).to have_been_requested
      end

      it "asks which workspace in the create-draft form" do
        modal = stub_slack_post("views.open")

        interact({ type: "shortcut", callback_id: "create_draft", team: { id: "T1" }, trigger_id: "t" })

        expect(modal.with do |request|
          picker = JSON.parse(request.body).dig("view", "blocks", 0)
          picker["block_id"] == "workspace_block" &&
            picker.dig("element", "options").pluck("value") == [north.id, south.id]
        end).to have_been_requested
      end

      def submit(workspace_id)
        payload = modal_submission("From the form")
        picked = { workspace: { selected_option: { value: workspace_id } } }
        payload[:view][:state][:values][:workspace_block] = picked if workspace_id
        interact(payload)
      end

      it "saves the form's draft in the workspace picked" do
        expect { submit(south.id) }.to change { south.drafts.count }.by(1)
      end

      it "asks again when a form without the picker is submitted" do
        expect { submit(nil) }.not_to change(Draft, :count)

        expect(response.parsed_body.dig("errors", "content_block")).to eq(Slack::DraftForm::CHOOSE_WORKSPACE)
      end

      it "refuses a picked workspace that is not connected to the team" do
        expect { submit(outsider.id) }.not_to change(Draft, :count)

        expect(response.parsed_body.dig("errors", "content_block")).to eq(Slack::DraftForm::WORKSPACE_GONE)
      end
    end

    describe "events" do
      let!(:message) { stub_slack_post("chat.postMessage") }

      it "answers a mention with the linked workspace's connection" do
        link("CSOUTH", "South")

        mention("CSOUTH")

        expect(message.with(headers: { "Authorization" => "Bearer xoxb-#{south.slug}" })).to have_been_requested
      end

      it "says how to link when mentioned in a channel that is not linked" do
        mention("C1")

        expect(message.with { |r| r.body.include?("Run `/olli workspace` to link this channel") })
          .to have_been_requested
      end
    end
  end

  it "matches no connection for a request that names no team" do
    saved_connection(north, slack_user: "UNORTH", platform_settings: {})

    expect { interact(message_action("No team", response_url: response_url).except(:team)) }
      .not_to change(Draft, :count)
  end
end
