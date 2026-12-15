# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Draft publishing idempotency", type: :request do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:account) { create(:social_account, workspace: workspace, user: user) }
  let(:draft) { create(:draft, workspace: workspace, user: user, content: "Hello LinkedIn!", platform: "linkedin") }
  let(:base) { "/v1/workspaces/#{workspace.slug}/drafts" }
  let(:headers) { auth_headers_for(user).merge("Idempotency-Key" => "key-1") }
  let(:soon) { 2.days.from_now.iso8601 }

  def schedule(target = draft, params: {}, as: headers)
    post "#{base}/#{target.id}/schedule", params: { social_account_id: account.id, scheduled_for: soon }.merge(params), headers: as
  end

  def publish_now(target = draft, params: {}, as: headers)
    post "#{base}/#{target.id}/publish_now", params: { social_account_id: account.id }.merge(params), headers: as
  end

  describe "schedule" do
    it "stores the key and draft on the event and answers 201", :aggregate_failures do
      schedule

      expect(response).to have_http_status(:created)
      event = CalendarEvent.sole
      expect(event).to have_attributes(idempotency_key: "key-1", draft_id: draft.id, social_account_id: account.id)
      expect(response.parsed_body["data"]["calendar_event_id"]).to eq(event.id)
    end

    it "answers a repeat with the original event and makes nothing new", :aggregate_failures do
      schedule
      first = response.parsed_body

      expect { schedule }.not_to change(CalendarEvent, :count)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to eq(first)
      expect(response.headers["Idempotent-Replay"]).to eq("true")
    end

    it "answers 409 for the same key with a different draft", :aggregate_failures do
      schedule
      other = create(:draft, workspace: workspace, user: user, content: "Another", platform: "linkedin")

      expect { schedule(other) }.not_to change(CalendarEvent, :count)

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["error"]).to include("code" => "idempotency_key_conflict")
    end

    it "answers 409 for the same key with a different account" do
      schedule
      other_account = create(:social_account, workspace: workspace, user: user)

      schedule(params: { social_account_id: other_account.id })

      expect(response).to have_http_status(:conflict)
    end

    it "makes separate events without a key" do
      without_key = auth_headers_for(user)

      expect do
        schedule(as: without_key)
        schedule(as: without_key, params: { scheduled_for: 3.days.from_now.iso8601 })
      end.to change(CalendarEvent, :count).by(2)
      expect(CalendarEvent.pluck(:idempotency_key)).to eq([nil, nil])
    end

    it "keeps keys apart between workspaces" do
      other_workspace = create(:workspace)
      other_user = member_of(other_workspace)
      other_account = create(:social_account, workspace: other_workspace, user: other_user)
      other_draft = create(:draft, workspace: other_workspace, user: other_user, content: "Hi", platform: "linkedin")
      schedule

      post "/v1/workspaces/#{other_workspace.slug}/drafts/#{other_draft.id}/schedule",
           params: { social_account_id: other_account.id, scheduled_for: soon },
           headers: auth_headers_for(other_user).merge("Idempotency-Key" => "key-1")

      expect(response).to have_http_status(:created)
      expect(CalendarEvent.count).to eq(2)
    end

    it "does not let a missing draft reveal another workspace's key" do
      schedule
      post "#{base}/#{SecureRandom.uuid}/schedule", params: { social_account_id: account.id, scheduled_for: soon }, headers: headers

      expect(response).to have_http_status(:not_found)
    end

    it "treats a save that loses the race on the unique index as a repeat", :aggregate_failures do
      schedule
      original = CalendarEvent.sole
      allow_any_instance_of(Api::V1::DraftPublishingController).to receive(:replay_idempotent_request) # rubocop:disable RSpec/AnyInstance

      expect { schedule }.not_to change(CalendarEvent, :count)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["data"]["calendar_event_id"]).to eq(original.id)
    end
  end

  describe "publish_now" do
    it "queues one send for two identical requests", :aggregate_failures do
      expect { publish_now }.to have_enqueued_job(PublishSocialPostJob).once
      first = response.parsed_body

      expect { publish_now }.not_to have_enqueued_job(PublishSocialPostJob)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["data"]["calendar_event_id"]).to eq(first["data"]["calendar_event_id"])
      expect(response.parsed_body["data"].keys).to eq(first["data"].keys)
      expect(CalendarEvent.count).to eq(1)
    end

    it "reports where the post is now on a repeat" do
      publish_now
      CalendarEvent.sole.update_columns(status: CalendarEvent.statuses[:published])

      publish_now

      expect(response.parsed_body["data"]["status"]).to eq("published")
    end

    it "answers 409 for the same key with a different draft" do
      publish_now
      other = create(:draft, workspace: workspace, user: user, content: "Another", platform: "linkedin")

      publish_now(other)

      expect(response).to have_http_status(:conflict)
    end
  end

  describe "the header" do
    it "accepts 255 characters" do
      schedule(as: auth_headers_for(user).merge("Idempotency-Key" => "k" * 255))

      expect(response).to have_http_status(:created)
    end

    [["an empty", ""], ["a blank", "   "], ["an overlong", "k" * 256]].each do |label, value|
      it "refuses #{label} key with 422 and creates nothing" do
        expect { schedule(as: auth_headers_for(user).merge("Idempotency-Key" => value)) }.not_to change(CalendarEvent, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]["code"]).to eq("invalid_idempotency_key")
      end
    end
  end
end
