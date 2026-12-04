# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Campaigns stay inside their workspace", type: :request do
  include ActiveJob::TestHelper

  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:headers) { auth_headers_for(user) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }

  let(:own_campaign) { create(:campaign, workspace: workspace, title: "Our launch") }
  let(:foreign_campaign) { create(:campaign, title: "Their secret launch") }
  let(:unknown_id) { SecureRandom.uuid }

  def expect_campaign_refused
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Campaign was not found in this workspace")
    expect(response.body).not_to include(foreign_campaign.title)
  end

  def included_campaign_ids
    Array(response.parsed_body["included"]).select { |item| item["type"] == "campaign" }.pluck("id")
  end

  # A row written before the check existed.
  def point_at_foreign_campaign(record)
    record.update_column(:campaign_id, foreign_campaign.id)
    record
  end

  describe "drafts" do
    def create_draft(campaign_id)
      post "#{base}/drafts", params: { draft: { content: "Hello", platform: "linkedin", campaign_id: campaign_id } },
                             headers: headers, as: :json
    end

    def update_draft(draft, attributes)
      patch "#{base}/drafts/#{draft.id}", params: { draft: attributes }, headers: headers, as: :json
    end

    let(:draft) { create(:draft, workspace: workspace, user: user, campaign: own_campaign) }

    describe "create" do
      it "accepts a campaign of the workspace" do
        create_draft(own_campaign.id)

        expect(response).to have_http_status(:created)
        expect(workspace.drafts.sole.campaign).to eq(own_campaign)
      end

      it "accepts no campaign, sent as null or as an empty string" do
        [nil, ""].each do |blank|
          create_draft(blank)

          expect(response).to have_http_status(:created)
        end
        expect(workspace.drafts.pluck(:campaign_id)).to eq([nil, nil])
      end

      it "refuses another workspace's campaign" do
        expect { create_draft(foreign_campaign.id) }.not_to change(Draft, :count)

        expect_campaign_refused
      end

      it "refuses an id that matches no campaign" do
        expect { create_draft(unknown_id) }.not_to change(Draft, :count)

        expect_campaign_refused
      end

      it "refuses an id that is not a UUID instead of dropping it" do
        expect { create_draft("not-a-uuid") }.not_to change(Draft, :count)

        expect_campaign_refused
      end
    end

    describe "update" do
      it "moves a draft to another campaign of the workspace" do
        other = create(:campaign, workspace: workspace)

        update_draft(draft, campaign_id: other.id)

        expect(response).to have_http_status(:ok)
        expect(draft.reload.campaign).to eq(other)
      end

      it "removes the campaign when sent null" do
        update_draft(draft, campaign_id: nil)

        expect(response).to have_http_status(:ok)
        expect(draft.reload.campaign_id).to be_nil
      end

      it "refuses another workspace's campaign" do
        update_draft(draft, campaign_id: foreign_campaign.id)

        expect_campaign_refused
        expect(draft.reload.campaign).to eq(own_campaign)
      end

      it "refuses an id that matches no campaign" do
        update_draft(draft, campaign_id: unknown_id)

        expect_campaign_refused
        expect(draft.reload.campaign).to eq(own_campaign)
      end

      it "refuses an id that is not a UUID instead of clearing the campaign" do
        update_draft(draft, campaign_id: "not-a-uuid")

        expect_campaign_refused
        expect(draft.reload.campaign).to eq(own_campaign)
      end

      it "still edits a draft that already points at another workspace's campaign" do
        point_at_foreign_campaign(draft)

        update_draft(draft, content: "Edited")

        expect(response).to have_http_status(:ok)
        expect(draft.reload.content).to eq("Edited")
        expect(response.body).not_to include(foreign_campaign.id)
      end
    end

    describe "reading" do
      it "includes the draft's own campaign" do
        get "#{base}/drafts/#{draft.id}", headers: headers

        expect(included_campaign_ids).to eq([own_campaign.id])
        expect(response.parsed_body.dig("data", "relationships", "campaign", "data", "id")).to eq(own_campaign.id)
      end

      it "does not show another workspace's campaign through a draft that already points at it" do
        point_at_foreign_campaign(draft)

        get "#{base}/drafts/#{draft.id}", headers: headers

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(foreign_campaign.title)
        expect(response.body).not_to include(foreign_campaign.id)

        get "#{base}/drafts", headers: headers

        expect(response.body).not_to include(foreign_campaign.id)
      end
    end

    describe "publishing" do
      let(:account) { create(:social_account, workspace: workspace, user: user) }

      def publish(draft)
        post "#{base}/drafts/#{draft.id}/publish_now", params: { social_account_id: account.id },
                                                       headers: headers, as: :json
      end

      def schedule(draft)
        post "#{base}/drafts/#{draft.id}/schedule",
             params: { social_account_id: account.id, scheduled_for: 1.day.from_now.iso8601 },
             headers: headers, as: :json
      end

      it "carries the draft's campaign onto the calendar event" do
        publish(draft)

        expect(response).to have_http_status(:created)
        expect(workspace.calendar_events.sole.campaign).to eq(own_campaign)
      end

      it "publishes without a campaign that belongs to another workspace" do
        publish(point_at_foreign_campaign(draft))

        expect(response).to have_http_status(:created)
        expect(workspace.calendar_events.sole.campaign_id).to be_nil
      end

      it "schedules without a campaign that belongs to another workspace" do
        schedule(point_at_foreign_campaign(draft))

        expect(response).to have_http_status(:created)
        expect(workspace.calendar_events.sole.campaign_id).to be_nil
      end
    end

    describe "the assistant's tools" do
      it "refuses another workspace's campaign too" do
        tool = Ai::AvatarToolRegistry.registry_for(user: user, workspace: workspace).find("create_draft")

        result = tool.call(content: "Hello", campaign_id: foreign_campaign.id)

        expect(result).to include(success: false)
        expect(Draft.count).to eq(0)
      end
    end
  end

  describe "calendar events" do
    def create_event(campaign_id, extra = {})
      post "#{base}/calendar_events",
           params: { calendar_event: { title: "Post", platform: "linkedin", scheduled_for: 1.day.from_now.iso8601,
                                       campaign_id: campaign_id }.merge(extra) },
           headers: headers, as: :json
    end

    def update_event(event, attributes, extra = {})
      patch "#{base}/calendar_events/#{event.id}", params: { calendar_event: attributes }.merge(extra),
                                                   headers: headers, as: :json
    end

    let(:event) { create(:calendar_event, workspace: workspace, user: user, campaign: own_campaign) }
    let(:weekly) { { recurrence: { frequency: "weekly", interval: 1, end_type: "after_occurrences", occurrences: 3 } } }

    it "accepts a campaign of the workspace" do
      create_event(own_campaign.id)

      expect(response).to have_http_status(:created)
      expect(workspace.calendar_events.sole.campaign).to eq(own_campaign)
    end

    it "refuses another workspace's campaign" do
      expect { create_event(foreign_campaign.id) }.not_to change(CalendarEvent, :count)

      expect_campaign_refused
    end

    it "refuses an id that matches no campaign" do
      expect { create_event(unknown_id) }.not_to change(CalendarEvent, :count)

      expect_campaign_refused
    end

    it "refuses another workspace's campaign on a repeating event" do
      expect { create_event(foreign_campaign.id, weekly) }.not_to change(CalendarEvent, :count)

      expect(RecurrenceSeries.count).to eq(0)
      expect_campaign_refused
    end

    it "refuses another workspace's campaign on update" do
      update_event(event, { campaign_id: foreign_campaign.id })

      expect_campaign_refused
      expect(event.reload.campaign).to eq(own_campaign)
    end

    it "refuses another workspace's campaign on a whole series" do
      create_event(own_campaign.id, weekly)
      first = workspace.calendar_events.order(:occurrence_index).first

      update_event(first, { campaign_id: foreign_campaign.id }, { recurrence_scope: "all" })

      expect_campaign_refused
      expect(workspace.calendar_events.distinct.pluck(:campaign_id)).to eq([own_campaign.id])
    end

    it "does not show another workspace's campaign through an event that already points at it" do
      point_at_foreign_campaign(event)

      get "#{base}/calendar_events/#{event.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(foreign_campaign.title)
      expect(response.body).not_to include(foreign_campaign.id)
    end

    it "still lets the publisher update an event that already points at another workspace's campaign" do
      point_at_foreign_campaign(event)

      expect(event.reload.update(status: :published)).to be(true)
    end
  end

  describe "tracked profiles" do
    let(:headers) { auth_headers_for(workspace.owner) }

    def create_profile(campaign_id)
      post "#{base}/tracked_profiles",
           params: { tracked_profile: { profile_type: "vip", display_name: "Vee", campaign_id: campaign_id } },
           headers: headers, as: :json
    end

    it "accepts a campaign of the workspace" do
      create_profile(own_campaign.id)

      expect(response).to have_http_status(:created)
      expect(workspace.tracked_profiles.sole.campaign).to eq(own_campaign)
    end

    it "refuses another workspace's campaign" do
      expect { create_profile(foreign_campaign.id) }.not_to change(TrackedProfile, :count)

      expect_campaign_refused
    end

    it "refuses an id that matches no campaign" do
      expect { create_profile(unknown_id) }.not_to change(TrackedProfile, :count)

      expect_campaign_refused
    end

    it "refuses another workspace's campaign on update" do
      create_profile(own_campaign.id)
      profile = workspace.tracked_profiles.sole

      patch "#{base}/tracked_profiles/#{profile.id}",
            params: { tracked_profile: { campaign_id: foreign_campaign.id } }, headers: headers, as: :json

      expect_campaign_refused
      expect(profile.reload.campaign).to eq(own_campaign)
    end
  end

  describe "compose prompts" do
    let(:headers) { auth_headers_for(workspace.owner) }

    def prompt_in(space, title, campaign: nil)
      ComposePrompt.create!(workspace: space, campaign: campaign, title: title, body: "Body", category: :custom)
    end

    def create_prompt(campaign_id)
      post "#{base}/compose_prompts",
           params: { compose_prompt: { title: "Ours", body: "Body", category: "custom", campaign_id: campaign_id } },
           headers: headers, as: :json
    end

    it "lists the workspace's prompts for its own campaign" do
      prompt_in(workspace, "Our campaign prompt", campaign: own_campaign)

      get "#{base}/compose_prompts", params: { campaign_id: own_campaign.id }, headers: headers

      expect(response.body).to include("Our campaign prompt")
    end

    it "does not list another workspace's prompts when asked for its campaign" do
      prompt_in(foreign_campaign.workspace, "Their private prompt", campaign: foreign_campaign)

      get "#{base}/compose_prompts", params: { campaign_id: foreign_campaign.id }, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("Their private prompt")
    end

    it "accepts a campaign of the workspace" do
      create_prompt(own_campaign.id)

      expect(response).to have_http_status(:created)
    end

    it "refuses another workspace's campaign" do
      expect { create_prompt(foreign_campaign.id) }.not_to change(ComposePrompt, :count)

      expect_campaign_refused
    end

    it "refuses an id that matches no campaign" do
      expect { create_prompt(unknown_id) }.not_to change(ComposePrompt, :count)

      expect_campaign_refused
    end

    it "refuses another workspace's campaign on update" do
      prompt = prompt_in(workspace, "Ours", campaign: own_campaign)

      patch "#{base}/compose_prompts/#{prompt.id}",
            params: { compose_prompt: { campaign_id: foreign_campaign.id } }, headers: headers, as: :json

      expect_campaign_refused
      expect(prompt.reload.campaign).to eq(own_campaign)
    end
  end
end
