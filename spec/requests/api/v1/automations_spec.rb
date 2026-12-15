# frozen_string_literal: true

require "rails_helper"

# Automations (spec 7, 12.2) and phase 3's acceptance checks (18.1):
# - an RSS item and a signed webhook each produce, in order, a Studio render, a
#   post from the campaign's next prompt, the image attached, and a scheduled
#   post at the next open slot; with Hold for approval, a waiting draft instead;
# - a bad signature returns 401, and a repeat returns the first run's id;
# - three failures turn the automation off.
# Each example follows one chain end to end, so failures are aggregated.
RSpec.describe "Automations", :aggregate_failures, type: :request do
  include_context "with every module on"
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  # Step 2 makes a Studio image, so the workspace is on a plan with Studio.
  let(:workspace) { create(:workspace, time_zone: "America/New_York").tap { |ws| put_on_plan(ws, "team") } }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let(:account) { create(:social_account, workspace: workspace, user: admin) }
  let(:campaign) { create(:campaign, workspace: workspace, title: "Find the Growth Constraint First") }
  let(:feed) { RssFeed.create!(workspace: workspace, creator: admin, name: "GrowthCast blog", url: "https://example.com/feed.xml") }
  let(:template) do
    definition = Studio::TemplateSchema.normalize(
      caption: { text: "Caption", bind: "{{title}}" },
      layers: [{ id: "photo", type: "image", x: 0, y: 0, width: 1080, height: 600, bind: "{{image}}" },
               { id: "headline", type: "text", x: 40, y: 700, width: 1000, height: 200, text: "Sample", bind: "{{title}}" }]
    )
    workspace.studio_templates.create!(name: "Article card", created_by: admin, status: "ready", definition: definition)
  end
  let(:written) { [] }

  def json = response.parsed_body

  before do
    3.times do |i|
      ComposePrompt.create!(workspace: workspace, campaign: campaign, title: "Prompt #{i + 1}", body: "PROMPT-#{i + 1}",
                            category: "custom", position: i)
    end
    # Every day, 9:30 AM and 11:00 AM, LinkedIn: the next open slot is one of these.
    PostingWindow.create!(workspace: workspace, name: "Morning", start_minute: 540, end_minute: 720, days: (0..6).to_a,
                          fixed_times: [570, 660], platforms: %w[linkedin])
    allow_any_instance_of(Ai::CampaignGenerationService).to receive(:generate_for_campaign) do |_service, **args| # rubocop:disable RSpec/AnyInstance
      written << args[:prompt_instructions]
      { recommendations: [{ "content" => "A post written with #{args[:prompt_instructions]}" }], tokens_used: 10 }
    end
    allow(PosthogService).to receive(:capture)
  end

  def automation!(**overrides)
    workspace.automations.create!({ name: "Blog article to scheduled post", created_by: admin, trigger_type: "rss_item",
                                    rss_feed: feed, studio_template: template, campaign: campaign,
                                    social_account_ids: [account.id], enabled: true }.merge(overrides))
  end

  def rss_item!(title: "A One-Page B2B SaaS Metrics Dashboard", published_at: 1.minute.from_now)
    asset = workspace.assets.create!(name: title, asset_type: :link, source_url: "https://example.com/#{SecureRandom.hex(3)}",
                                     uploaded_by_id: admin.id)
    RssFeedItem.create!(workspace: workspace, rss_feed: feed, asset: asset, guid: SecureRandom.uuid, title: title,
                        url: "https://example.com/posts/#{SecureRandom.hex(3)}", description: "<p>How to see the numbers.</p>",
                        published_at: published_at)
  end

  def sign(secret, body, at: Time.current.to_i)
    "t=#{at},v1=#{OpenSSL::HMAC.hexdigest("SHA256", secret, "#{at}.#{body}")}"
  end

  def hook(automation, secret, payload, headers: {}, at: Time.current.to_i)
    body = payload.to_json
    signed = { "CONTENT_TYPE" => "application/json", "X-Olli-Signature" => sign(secret, body, at: at) }
    post "/v1/hooks/in/#{automation.webhook_token}", params: body, headers: signed.merge(headers)
  end

  describe "reading and changing them" do
    it "lets members read the list with each sentence, and only admins change it" do
      automation!

      get "#{base}/automations", headers: auth_headers_for(member)
      expect(response).to have_http_status(:ok)
      expect(json.dig("data", 0, "attributes", "summary")).to eq(
        "When a new item appears in GrowthCast blog, make an image from the Article card template, write a post from " \
        "Find the Growth Constraint First using each of its 3 prompts in turn, attach the image, and schedule it on " \
        "LinkedIn at the next open slot on the calendar."
      )
      expect(json["meta"]).to include("total" => 1, "enabled" => 1, "runs_this_month" => 0)

      post "#{base}/automations", params: { automation: { name: "Mine", trigger_type: "rss_item" } }, headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)
      post "#{base}/automations/#{workspace.automations.first.id}/disable", headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)
    end

    it "creates automations off, returns a webhook secret once, and never lists it" do
      post "#{base}/automations", params: { automation: { name: "Webhook to post for approval", trigger_type: "webhook" } },
                                  headers: auth_headers_for(admin)
      expect(response).to have_http_status(:created)
      secret = json.dig("meta", "webhook_secret")
      id = json.dig("data", "id")
      expect(secret).to start_with("whsec_")
      expect(json.dig("data", "attributes")).to include("enabled" => false, "has_secret" => true)
      expect(json.dig("data", "attributes", "webhook_url")).to match(%r{/v1/hooks/in/[\w-]{40,}\z})

      get "#{base}/automations/#{id}", headers: auth_headers_for(admin)
      expect(response.body).not_to include(secret)
      get "#{base}/automations", headers: auth_headers_for(admin)
      expect(response.body).not_to include(secret)

      post "#{base}/automations/#{id}/rotate_secret", headers: auth_headers_for(admin)
      expect(json.dig("meta", "webhook_secret")).to start_with("whsec_").and(satisfy { |s| s != secret })
    end

    it "checks every step before turning one on" do
      automation = automation!(enabled: false, studio_template: nil, social_account_ids: [])

      post "#{base}/automations/#{automation.id}/enable", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "code")).to eq("AUTOMATION_NOT_READY")
      expect(json.dig("error", "details")).to eq(["Choose a Studio template.", "Choose at least one connected account."])

      automation.update!(studio_template: template, social_account_ids: [account.id])
      post "#{base}/automations/#{automation.id}/enable", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:ok)
      expect(automation.reload.enabled).to be(true)
    end

    it "cannot be turned on, and stops at step 2, on a plan without Studio" do
      automation = automation!(enabled: false)
      workspace.workspace_subscription.update!(subscription_plan: plan_for("free"))

      post "#{base}/automations/#{automation.id}/enable", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "details")).to eq([Automation::NO_STUDIO_PLAN])

      automation.update_columns(enabled: true)
      perform_enqueued_jobs { Automations::Trigger.rss_item!(rss_item!) }
      run = automation.runs.sole
      expect([run.status, run.failed_step, run.error]).to eq(["failed", 2, Automation::NO_STUDIO_PLAN])
      expect(StudioRender.count).to eq(0)
    end

    it "refuses parts from another workspace" do
      other = create(:campaign)
      post "#{base}/automations", params: { automation: { name: "Bad", trigger_type: "rss_item", campaign_id: other.id } },
                                  headers: auth_headers_for(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "message")).to eq("Campaign belongs to another workspace")
    end
  end

  describe "an RSS item" do
    it "makes an image, writes from the next prompt, attaches the image and schedules at the next open slot" do
      automation = automation!
      first = rss_item!
      second = rss_item!(title: "Growth Consultant, Agency or Growth Hire?")

      perform_enqueued_jobs { Automations::Trigger.rss_item!(first) }
      perform_enqueued_jobs { Automations::Trigger.rss_item!(second) }

      runs = automation.runs.order(:created_at).to_a
      expect(runs.map(&:status)).to eq(%w[scheduled scheduled])
      run = runs.first
      expect(run.studio_render).to be_present
      expect(run.studio_render.rss_feed_item).to eq(first)
      # Each of the campaign's prompts in turn.
      expect(written).to eq(%w[PROMPT-1 PROMPT-2])

      event = run.calendar_events.sole
      expect(event.content).to start_with("A post written with PROMPT-1").and(end_with(first.url))
      expect(Social::MediaList.asset_ids(event.media_items)).to eq([run.studio_render.asset_id])
      expect(event.social_account_id).to eq(account.id)
      local = event.scheduled_for.in_time_zone(workspace.tz)
      expect([local.hour, local.min]).to eq([9, 30]).or eq([11, 0])
      expect(run.scheduled_for).to eq(event.scheduled_for)
      expect(automation.reload.last_run_at).to be_present
    end

    it "runs once per item, and never on items from before the automation was made" do
      old = rss_item!(published_at: 1.day.ago)
      automation = automation!
      fresh = rss_item!

      perform_enqueued_jobs do
        Automations::Trigger.rss_item!(old)
        2.times { Automations::Trigger.rss_item!(fresh) }
      end

      expect(automation.runs.pluck(:rss_feed_item_id)).to eq([fresh.id])
    end

    it "starts from the feed sync and marks the Feed card the item made" do
      automation = automation!
      allow_any_instance_of(RssFeedService).to receive(:fetch).and_return( # rubocop:disable RSpec/AnyInstance
        title: "GrowthCast blog",
        items: [{ guid: "g-1", url: "https://example.com/posts/one", title: "One", description: "Summary",
                  published_at: 1.minute.from_now }]
      )

      perform_enqueued_jobs { RssFeedSyncService.new(feed).call }

      run = automation.runs.sole
      expect(run.status).to eq("scheduled")
      expect(run.feed_item).to eq(workspace.feed_items.find_by(source_type: "rss_item", source_id: run.rss_feed_item_id))

      # The card says an automation has already scheduled a post from it.
      run.feed_item.update!(status: "approved")
      get "#{base}/feed_items", headers: auth_headers_for(member)
      card = json["data"].find { |item| item["id"] == run.feed_item_id }
      expect(card.dig("attributes", "automation_scheduled")).to be(true)
    end

    it "holds the post in Drafts and says why when no slot is open in the next 14 days" do
      PostingWindow.update_all(platforms: %w[twitter])
      automation = automation!

      perform_enqueued_jobs { Automations::Trigger.rss_item!(rss_item!) }

      run = automation.runs.sole
      expect(run.status).to eq("drafted")
      expect(run.error).to eq(Automations::Timing::NO_SLOT)
      expect(run.draft.content).to start_with("A post written with PROMPT-1")
      expect(CalendarEvent.where(workspace: workspace)).to be_empty
    end
  end

  describe "a signed webhook" do
    let(:automation) { automation!(name: "Webhook to post", trigger_type: "webhook", rss_feed: nil) }
    let(:payload) { { title: "We launched the dashboard", url: "https://example.com/launch", summary: "It is out." } }

    before { automation }

    def secret = automation.webhook_secret

    it "makes the same chain and returns the run id" do
      perform_enqueued_jobs { hook(automation, secret, payload) }

      expect(response).to have_http_status(:accepted)
      run = AutomationRun.find(json.dig("data", "run_id"))
      expect(run.status).to eq("scheduled")
      expect(run.studio_render).to be_present
      expect(run.payload).to eq(payload.stringify_keys)
      event = run.calendar_events.sole
      expect(event.content).to start_with("A post written with PROMPT-1").and(end_with("https://example.com/launch"))
      expect(Social::MediaList.asset_ids(event.media_items)).to eq([run.studio_render.asset_id])
    end

    it "reads remapped field names and keeps no secrets from the body" do
      automation.update!(field_map: { "title" => "headline", "url" => "link" })
      perform_enqueued_jobs { hook(automation, secret, { headline: "Remapped", link: "https://example.com/r", api_key: "k-1" }) }

      run = AutomationRun.find(json.dig("data", "run_id"))
      expect(run.title).to eq("Remapped")
      expect(run.payload).to eq("headline" => "Remapped", "link" => "https://example.com/r")
    end

    it "returns 401 for a wrong, missing or old signature, and 422 without a title" do
      hook(automation, "whsec_wrong", payload)
      expect(response).to have_http_status(:unauthorized)

      post "/v1/hooks/in/#{automation.webhook_token}", params: payload.to_json, headers: { "CONTENT_TYPE" => "application/json" }
      expect(response).to have_http_status(:unauthorized)

      hook(automation, secret, payload, at: 6.minutes.ago.to_i)
      expect(response).to have_http_status(:unauthorized)

      post "/v1/hooks/in/not-a-token", params: "{}", headers: { "X-Olli-Signature" => sign(secret, "{}") }
      expect(response).to have_http_status(:unauthorized)

      hook(automation, secret, { url: "https://example.com/x" })
      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "code")).to eq("missing_title")
      expect(AutomationRun.count).to eq(0)
    end

    it "returns the first run's id for a repeat, by Idempotency-Key or by url" do
      hook(automation, secret, payload, headers: { "Idempotency-Key" => "launch-1" })
      first = json.dig("data", "run_id")
      hook(automation, secret, payload.merge(title: "Changed"), headers: { "Idempotency-Key" => "launch-1" })
      expect(response).to have_http_status(:accepted)
      expect(json["data"]).to include("run_id" => first, "repeat" => true)

      hook(automation, secret, payload)
      by_url = json.dig("data", "run_id")
      hook(automation, secret, payload)
      expect(json.dig("data", "run_id")).to eq(by_url)

      travel 25.hours do
        hook(automation, secret, payload)
        expect(json.dig("data", "run_id")).not_to eq(by_url)
      end
    end

    it "refuses a turned-off automation after checking the signature" do
      automation.update!(enabled: false)
      hook(automation, secret, payload)
      expect(response).to have_http_status(:conflict)
    end

    context "with Hold for approval ticked" do
      before { automation.update!(hold_for_approval: true) }

      it "saves a waiting draft that Drafts marks, and tells admins" do
        perform_enqueued_jobs { hook(automation, secret, payload) }

        run = AutomationRun.find(json.dig("data", "run_id"))
        expect(run.status).to eq("held")
        expect(run.draft.approval_state).to eq("waiting")
        expect(run.draft.media_items.pluck("asset_id")).to eq([run.studio_render.asset_id])
        expect(CalendarEvent.where(workspace: workspace)).to be_empty
        expect(Notification.where(user: admin, notification_type: "automation_draft_waiting")).to exist

        get "#{base}/drafts", headers: auth_headers_for(admin)
        listed = json["data"].find { |row| row["id"] == run.draft_id }
        expect(listed.dig("attributes", "approval_state")).to eq("waiting")
      end

      it "schedules it only when an admin approves, at the planned slot, once" do
        perform_enqueued_jobs { hook(automation, secret, payload) }
        run = AutomationRun.find(json.dig("data", "run_id"))
        draft = run.draft

        at = 2.days.from_now.iso8601
        post "#{base}/drafts/#{draft.id}/schedule", params: { social_account_id: account.id, scheduled_for: at }, headers: auth_headers_for(member)
        expect(response).to have_http_status(:forbidden)
        post "#{base}/drafts/#{draft.id}/approve", headers: auth_headers_for(member)
        expect(response).to have_http_status(:forbidden)

        post "#{base}/drafts/#{draft.id}/approve", headers: auth_headers_for(admin)
        expect(response).to have_http_status(:created)
        expect(draft.reload.approval_state).to eq("approved")
        event = CalendarEvent.find(json.dig("data", "calendar_event_ids").sole)
        expect([event.scheduled_for, run.reload.status]).to eq([run.scheduled_for, "scheduled"])

        post "#{base}/drafts/#{draft.id}/approve", headers: auth_headers_for(admin)
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  describe "tests" do
    it "runs on the newest item, saves a draft, schedules nothing and keeps the prompt" do
      automation = automation!(enabled: false)
      rss_item!(title: "Older", published_at: 2.days.ago)
      rss_item!(title: "Newest", published_at: 1.hour.ago)

      perform_enqueued_jobs { post "#{base}/automations/#{automation.id}/test", headers: auth_headers_for(admin) }

      expect(response).to have_http_status(:accepted)
      run = automation.runs.sole
      expect(run).to have_attributes(test: true, status: "drafted", title: "Newest")
      expect(run.draft).to be_present
      expect(CalendarEvent.where(workspace: workspace)).to be_empty
      expect(automation.reload.prompt_cursor).to eq(0)

      get "#{base}/automations/#{automation.id}/runs", headers: auth_headers_for(member)
      expect(json.dig("data", 0, "attributes")).to include("test" => true, "outcome" => "Test: saved as a draft, nothing scheduled")
    end
  end

  describe "failures" do
    it "records the failing step, tells the creator, and turns the automation off after three in a row" do
      automation = automation!
      allow_any_instance_of(Ai::CampaignGenerationService).to receive(:generate_for_campaign) # rubocop:disable RSpec/AnyInstance
        .and_return({ recommendations: [] })

      3.times { perform_enqueued_jobs { Automations::Trigger.rss_item!(rss_item!) } }

      runs = automation.runs.order(:created_at)
      expect(runs.map(&:status)).to eq(%w[failed failed failed])
      expect(runs.first).to have_attributes(failed_step: 3, error: "The campaign returned no post.")
      expect(runs.first.draft).to be_nil
      expect(CalendarEvent.where(workspace: workspace)).to be_empty
      expect(automation.reload).to have_attributes(enabled: false, consecutive_failures: 3)
      expect(Notification.where(user: admin, notification_type: "automation_failed").count).to eq(3)
      expect(Notification.where(user: admin, notification_type: "automation_disabled")).to exist
    end

    it "starts the count again after a run that works" do
      automation = automation!(consecutive_failures: 2)
      perform_enqueued_jobs { Automations::Trigger.rss_item!(rss_item!) }
      expect(automation.reload).to have_attributes(enabled: true, consecutive_failures: 0)
    end
  end
end
