# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Social accounts and posting", :x_on_plan do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let!(:own) { create(:social_account, workspace: workspace, user: member) }
  let!(:company) do
    create(:social_account, workspace: workspace, user: admin, platform_name: "facebook", account_type: "organization")
  end
  let!(:admins_profile) { create(:social_account, workspace: workspace, user: admin, platform_name: "twitter") }

  def listed_ids(user)
    get "#{base}/social_accounts", headers: auth_headers_for(user)
    response.parsed_body["data"].pluck("id")
  end

  it "shows members their own accounts and admins the company ones too" do
    expect(listed_ids(member)).to contain_exactly(own.id)
    expect(listed_ids(admin)).to contain_exactly(company.id, admins_profile.id)
  end

  it "backfills accounts for an existing LinkedIn connection" do
    create(:integration, workspace: workspace, user: member, platform: "linkedin",
                         platform_settings: { "linkedin_user_id" => "old", "display_name" => "Old",
                                              "selected_organization_id" => "7", "selected_organization_name" => "Org" })

    get "#{base}/social_accounts", headers: auth_headers_for(member)

    expect(response.parsed_body["data"].pluck("name")).to include("Old", "Org")
  end

  it "schedules one post per chosen account" do
    expect do
      post "#{base}/social_posts", headers: auth_headers_for(admin),
                                   params: { social_account_ids: [company.id, admins_profile.id], content: "Hi",
                                             scheduled_for: 1.day.from_now.iso8601 }
    end.to change(CalendarEvent, :count).by(2)

    expect(response).to have_http_status(:created)
    expect(CalendarEvent.pluck(:platform)).to contain_exactly("facebook", "twitter")
    expect(CalendarEvent.distinct.pluck(:status)).to eq(["scheduled"])
  end

  it "approves the agent drafts the post was staged from, and only ones this person may approve", :aggregate_failures do
    writer = AgentRun.create!(workspace: workspace, user: admin, agent: "platform_writer", trigger: "agent",
                              status: "succeeded", input: {}, trace_id: "t", span_id: "s")
    facebook = create(:draft, workspace: workspace, user: admin, platform: "facebook", agent_run: writer,
                              approval_state: "waiting")
    twitter = create(:draft, workspace: workspace, user: admin, platform: "twitter", agent_run: writer,
                             approval_state: "waiting")
    members = create(:draft, workspace: workspace, user: member, agent_run: writer, approval_state: "waiting")
    at = 1.day.from_now.change(sec: 0)

    post "#{base}/social_posts", headers: auth_headers_for(admin), as: :json,
                                 params: { social_account_ids: [company.id, admins_profile.id], content: "Hi",
                                           versions: { twitter: { content: "Hi on X" } }, scheduled_for: at.iso8601,
                                           draft_ids: [facebook.id, twitter.id, members.id] }

    expect(response).to have_http_status(:created)
    expect([facebook, twitter].map { |draft| draft.reload.approval_state }).to eq(%w[approved approved])
    expect(facebook.scheduled_for).to eq(at)
    expect(facebook.approved_by).to eq(admin)
    expect(members.reload.approval_state).to eq("waiting")
  end

  it "publishes now when no time is given" do
    expect do
      post "#{base}/social_posts", headers: auth_headers_for(member), params: { social_account_ids: [own.id], content: "Hi" }
    end.to have_enqueued_job(PublishSocialPostJob)

    expect(response.parsed_body.dig("data", 0, "attributes", "status")).to eq("publishing")
  end

  it "does not queue Bluesky when the YouTube version lacks a video" do
    did = "did:plc:#{"a" * 24}"
    accounts = { "bluesky" => did, "youtube" => "channel" }.map do |platform, id|
      create(:social_account, workspace: workspace, user: member, platform_name: platform, external_id: id)
    end
    post "#{base}/social_posts", headers: auth_headers_for(member), as: :json,
                                 params: { social_account_ids: accounts.map(&:id), content: "Shared copy",
                                           versions: { youtube: { title: "Video", content: "", made_for_kids: false } } }
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.dig("error", "details").join).to include("YouTube needs a video")
    expect(CalendarEvent.count).to eq(0)
  end

  describe "fit_media_sizes" do
    def sized(width, height)
      video_asset(workspace, member).tap { |asset| asset.file.blob.update!(metadata: { "width" => width, "height" => height }) }
    end

    let!(:wide) { sized(1920, 1080) }
    let!(:square) { sized(1080, 1080).tap { |size| Assets::SizeGroup.new(wide).merge([size]) } }

    def post_video(**extra)
      post "#{base}/social_posts", headers: auth_headers_for(member), as: :json,
                                   params: { social_account_ids: [own.id], content: "Launch film", media_asset_id: wide.id,
                                             scheduled_for: 1.day.from_now.iso8601, **extra }
    end

    it "sends each network the size that fits it" do
      post_video(fit_media_sizes: true)

      expect(response).to have_http_status(:created)
      expect(CalendarEvent.sole.media_asset_id).to eq(square.id)
    end

    it "sends the file as chosen by default" do
      post_video

      expect(response).to have_http_status(:created)
      expect(CalendarEvent.sole.media_asset_id).to eq(wide.id)
    end
  end

  it "creates nothing when one account rejects the post" do
    expect do
      post "#{base}/social_posts", headers: auth_headers_for(admin),
                                   params: { social_account_ids: [company.id, admins_profile.id], content: "a" * 300 }
    end.not_to change(CalendarEvent, :count)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.dig("error", "message")).to include("280")
  end

  it "refuses a colleague's personal profile, even for an admin" do
    post "#{base}/social_posts", headers: auth_headers_for(admin), params: { social_account_ids: [own.id], content: "Hi" }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(CalendarEvent.count).to eq(0)
  end

  describe "calendar events" do
    let(:time) { 2.days.from_now.change(sec: 0) }

    def create_event(user, **attributes)
      post "#{base}/calendar_events", headers: auth_headers_for(user),
                                      params: { calendar_event: { title: "T", content: "Body", scheduled_for: time.iso8601,
                                                                  **attributes } }
      CalendarEvent.order(:created_at).last
    end

    it "takes platform and status from the account" do
      event = create_event(member, social_account_id: own.id, status: "published", platform: "slack")

      expect(event).to have_attributes(platform: "linkedin", status: "scheduled", integration_id: own.integration_id)
    end

    it "rejects a past time for a post that would publish" do
      create_event(member, social_account_id: own.id, scheduled_for: 1.hour.ago.iso8601)

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "lets an admin rename but not rewrite a member's personal post" do
      event = create_event(member, social_account_id: own.id)

      patch "#{base}/calendar_events/#{event.id}", headers: auth_headers_for(admin),
                                                   params: { calendar_event: { content: "Hijacked" } }
      expect(response).to have_http_status(:unprocessable_entity)

      patch "#{base}/calendar_events/#{event.id}", headers: auth_headers_for(admin),
                                                   params: { calendar_event: { title: "New title", content: "Body",
                                                                               social_account_id: own.id,
                                                                               scheduled_for: time.iso8601 } }
      expect(response).to have_http_status(:ok)
    end

    it "freezes a published post and ignores status edits" do
      event = create_event(member, social_account_id: own.id)
      event.update_columns(status: CalendarEvent.statuses[:published])

      patch "#{base}/calendar_events/#{event.id}", headers: auth_headers_for(member),
                                                   params: { calendar_event: { content: "Later edit" } }
      expect(response).to have_http_status(:unprocessable_entity)

      patch "#{base}/calendar_events/#{event.id}", headers: auth_headers_for(member),
                                                   params: { calendar_event: { status: "scheduled" } }
      expect(event.reload.status).to eq("published")
    end

    it "re-queues a failed post that is given a new time" do
      event = create_event(member, social_account_id: own.id)
      event.update_columns(status: CalendarEvent.statuses[:failed], publish_error: "boom")

      patch "#{base}/calendar_events/#{event.id}", headers: auth_headers_for(member),
                                                   params: { calendar_event: { scheduled_for: (time + 1.day).iso8601 } }

      expect(event.reload).to have_attributes(status: "scheduled", publish_error: nil)
    end

    it "retries a failed post" do
      event = create_event(member, social_account_id: own.id)
      event.update_columns(status: CalendarEvent.statuses[:failed], publish_error: "boom")

      expect { post "#{base}/calendar_events/#{event.id}/retry", headers: auth_headers_for(member) }
        .to have_enqueued_job(PublishSocialPostJob)
      expect(event.reload.status).to eq("publishing")
    end

    it "edits a series without touching occurrences already sent" do
      create_event(member, social_account_id: own.id,
                           recurrence: { frequency: "daily", interval: 1, end_type: "after_occurrences", occurrences: 3 })
      first, second, third = CalendarEvent.order(:occurrence_index).to_a
      first.update_columns(status: CalendarEvent.statuses[:published])

      patch "#{base}/calendar_events/#{second.id}", headers: auth_headers_for(member),
                                                    params: { recurrence_scope: "all",
                                                              calendar_event: { content: "Edited" } }

      expect([first, second, third].map { |e| e.reload.content }).to eq(%w[Body Edited Edited])
    end

    it "keeps an image that a scheduled post needs" do
      asset = image_asset(workspace, member)
      create_event(member, social_account_id: own.id, media_asset_id: asset.id)

      delete "#{base}/assets/#{asset.id}", headers: auth_headers_for(member)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(Asset.exists?(asset.id)).to be(true)
    end
  end

  describe "disconnecting" do
    it "is limited to the owner or an admin" do
      delete "#{base}/social_connections/#{company.integration_id}", headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)

      delete "#{base}/social_connections/#{own.integration_id}", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:ok)
      expect(own.reload.status).to eq("inactive")
    end
  end
end
