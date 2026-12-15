# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Draft publishing minimum gap", type: :request do
  include ActiveJob::TestHelper

  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:account) { create(:social_account, workspace: workspace, user: user) }
  let(:draft) { create(:draft, workspace: workspace, user: user, content: "Hello LinkedIn!", platform: "linkedin") }
  let(:base) { "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}" }
  let(:jwt) { auth_headers_for(user) }
  let(:first_time) { 2.days.from_now.change(usec: 0) }

  def schedule(time, params: {}, headers: jwt)
    post "#{base}/schedule", params: { social_account_id: account.id, scheduled_for: time.iso8601 }.merge(params), headers: headers
  end

  def existing(time, status: :scheduled, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account, content: "x",
                            scheduled_for: time, status: status, **attributes)
  end

  context "with a signed-in person using the web app" do
    it "does not hold back posts that are close together", :aggregate_failures do
      existing(first_time)

      expect { schedule(first_time + 10.minutes) }.to change(CalendarEvent, :count).by(1)

      expect(response).to have_http_status(:created)
    end

    it "refuses the close post when asked to with enforce_min_gap", :aggregate_failures do
      existing(first_time)

      expect { schedule(first_time + 10.minutes, params: { enforce_min_gap: true }) }.not_to change(CalendarEvent, :count)

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["error"]).to include("code" => "min_gap", "next_allowed_at" => (first_time + 60.minutes).utc.iso8601)
    end

    it "accepts a post at the gap or beyond with enforce_min_gap" do
      existing(first_time)

      schedule(first_time + 60.minutes, params: { enforce_min_gap: "true" })

      expect(response).to have_http_status(:created)
    end

    it "treats enforce_min_gap=false as off" do
      existing(first_time)

      schedule(first_time + 1.minute, params: { enforce_min_gap: false })

      expect(response).to have_http_status(:created)
    end
  end

  context "with an API key" do
    let(:headers) { { "X-API-Key" => ApiKey.generate_for(user, name: "k").fetch(:token) } }

    before { put_on_plan(workspace, "team") }

    it "enforces the gap without being asked", :aggregate_failures do
      existing(first_time)

      expect { schedule(first_time + 10.minutes, headers: headers) }.not_to change(CalendarEvent, :count)

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["error"]["code"]).to eq("min_gap")
    end

    it "lets a post past the gap through" do
      existing(first_time)

      schedule(first_time + 61.minutes, headers: headers)

      expect(response).to have_http_status(:created)
    end

    it "refuses publish_now just after a post went out", :aggregate_failures do
      existing(10.minutes.ago, status: :published, published_at: 10.minutes.ago)

      expect do
        post "#{base}/publish_now", params: { social_account_id: account.id }, headers: headers
      end.not_to have_enqueued_job(PublishSocialPostJob)

      expect(response).to have_http_status(:conflict)
      expect(Time.zone.parse(response.parsed_body.dig("error", "next_allowed_at"))).to be_within(2.seconds).of(50.minutes.from_now)
    end

    it "publishes now when the account is quiet" do
      expect do
        post "#{base}/publish_now", params: { social_account_id: account.id }, headers: headers
      end.to have_enqueued_job(PublishSocialPostJob)

      expect(response).to have_http_status(:created)
    end

    it "answers a repeat of an accepted request instead of a gap error" do
      keyed = headers.merge("Idempotency-Key" => "abc")
      schedule(first_time, headers: keyed)

      schedule(first_time, headers: keyed)

      expect(response).to have_http_status(:created)
    end

    it "uses the account's own gap" do
      account.update!(min_gap_minutes: 5)
      existing(first_time)

      schedule(first_time + 10.minutes, headers: headers)

      expect(response).to have_http_status(:created)
    end
  end

  it "does not tell someone about the schedule of an account they cannot use" do
    someone_elses = create(:social_account, workspace: workspace, user: member_of(workspace))
    create(:calendar_event, workspace: workspace, user: user, social_account: someone_elses, content: "x",
                            scheduled_for: first_time)

    post "#{base}/schedule", params: { social_account_id: someone_elses.id, scheduled_for: first_time.iso8601, enforce_min_gap: true },
                             headers: jwt

    expect(response.parsed_body.dig("error", "code")).to eq("INVALID_POST")
  end

  it "locks the account while checking and saving", :aggregate_failures do
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?("FOR UPDATE") }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      schedule(first_time, params: { enforce_min_gap: true })
    end

    expect(response).to have_http_status(:created)
    expect(queries.grep(/social_accounts/)).not_to be_empty
  end

  it "lets only one of two simultaneous requests through", :truncation do
    put_on_plan(workspace, "team")
    key = ApiKey.generate_for(user, name: "k").fetch(:token)
    account
    draft
    statuses = Array.new(2) do |index|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          session = ActionDispatch::Integration::Session.new(Rails.application)
          session.post "#{base}/schedule", params: { social_account_id: account.id, scheduled_for: (first_time + index.minutes).iso8601 },
                                           headers: { "X-API-Key" => key }
          session.response.status
        end
      end
    end.map(&:value)

    expect(statuses.sort).to eq([201, 409])
    expect(CalendarEvent.where(social_account_id: account.id).count).to eq(1)
  end
end
