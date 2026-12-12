# frozen_string_literal: true

require "rails_helper"

# Posting windows (spec 8, 12.3) and phase 2's second acceptance check (18.1):
# each outside-window policy behaves as in 8.5 through every scheduling path.
# The MCP server's tools call these same endpoints; the Avatar's are covered in
# spec/services/ai/posting_tools_spec.rb.
RSpec.describe "Posting windows", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace, time_zone: "America/New_York") }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let(:tz) { workspace.tz }
  # Next Monday, so every time below is in the future.
  let(:monday) { Time.current.in_time_zone(tz).to_date.next_occurring(:monday) + 7 }

  def at(clock, day: monday)
    hour, min = clock.split(":").map(&:to_i)
    tz.local(day.year, day.month, day.day, hour, min)
  end

  def window!(**overrides)
    PostingWindow.create!({ workspace: workspace, name: "Morning", start_minute: 540, end_minute: 720, days: (0..4).to_a,
                            fixed_times: [570, 660], platforms: %w[linkedin twitter] }.merge(overrides))
  end

  def json = response.parsed_body

  describe "the windows" do
    let(:window_params) do
      { name: "Morning", start_minute: 540, end_minute: 720, days: [0, 1, 2, 3, 4], fixed_times: [570, 660],
        platforms: %w[linkedin twitter facebook] }
    end

    it "lets members read the windows, each with its sentence, but not change them" do
      window!(platforms: %w[linkedin twitter facebook])

      get "#{base}/posting_windows", headers: auth_headers_for(member)
      expect(response).to have_http_status(:ok)
      expect(json.dig("data", 0, "attributes", "sentence"))
        .to eq("9 AM to 12 PM, Mon to Fri. Posts go out at 9:30 AM and 11:00 AM on LinkedIn, X and Facebook, from anyone.")
      expect(json.dig("meta", "settings")).to eq("min_gap_minutes" => 45, "min_gap_scope" => "account", "outside_window_policy" => "warn")
      expect(json.dig("meta", "time_zone")).to eq("America/New_York")

      post "#{base}/posting_windows", params: { posting_window: window_params }, headers: auth_headers_for(member), as: :json
      expect(response).to have_http_status(:forbidden)
    end

    it "sends posting_window_saved with the timing mode, network count and team" do
      allow(PosthogService).to receive(:capture)

      post "#{base}/posting_windows", headers: auth_headers_for(admin), as: :json,
                                      params: { posting_window: { name: "Lunch", start_minute: 720, end_minute: 780, days: [0, 1],
                                                                  timing_mode: "fixed_times", fixed_times: [735], platforms: %w[linkedin] } }

      expect(response).to have_http_status(:created), response.body
      expect(PosthogService).to have_received(:capture).with(
        hash_including(event: "posting_window_saved",
                       properties: hash_including(timing_mode: "fixed_times", platforms_count: 1, has_team: false, role: "admin"))
      )
    end

    it "lets admins add windows, with warnings that do not block saving" do
      post "#{base}/posting_windows", params: { posting_window: window_params }, headers: auth_headers_for(admin), as: :json
      expect(response).to have_http_status(:created)
      expect(json.dig("meta", "warnings")).to eq([])

      late = window_params.merge(name: "Late", start_minute: 660, end_minute: 840, fixed_times: [900])
      post "#{base}/posting_windows", headers: auth_headers_for(admin), as: :json, params: { posting_window: late }
      expect(response).to have_http_status(:created)
      expect(json.dig("meta", "warnings").pluck("message")).to eq(
        ["This overlaps Morning. Where two windows overlap, the one that starts first takes the post.",
         "A set time falls outside these hours and is ignored."]
      )
    end

    it "lets admins change and delete windows" do
      id = window!.id
      patch "#{base}/posting_windows/#{id}", params: { posting_window: { platforms: [] } }, headers: auth_headers_for(admin), as: :json
      expect(json.dig("meta", "warnings").pluck("code")).to include("no_platforms")

      delete "#{base}/posting_windows/#{id}", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:no_content)
      expect(workspace.posting_windows.count).to eq(0)
    end

    it "refuses an end time that is not after the start" do
      post "#{base}/posting_windows", headers: auth_headers_for(admin), as: :json,
                                      params: { posting_window: window_params.merge(end_minute: 540) }

      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "message")).to eq("The end time is not after the start time.")
    end

    it "lets admins change the rules across windows, and refuses unknown values" do
      patch "#{base}/posting_settings", headers: auth_headers_for(member), as: :json, params: { posting_settings: { min_gap_minutes: 30 } }
      expect(response).to have_http_status(:forbidden)

      patch "#{base}/posting_settings", headers: auth_headers_for(admin), as: :json,
                                        params: { posting_settings: { min_gap_minutes: 30, outside_window_policy: "block" } }
      expect(json.dig("data", "attributes")).to eq("min_gap_minutes" => 30, "min_gap_scope" => "account", "outside_window_policy" => "block")

      patch "#{base}/posting_settings", headers: auth_headers_for(admin), as: :json, params: { posting_settings: { min_gap_scope: "team" } }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "tells each person whether a team window is open to them" do
      team = workspace.teams.create!(name: "Leadership", creator: admin)
      workspace.posting_windows.create!(name: "Leaders", start_minute: 900, end_minute: 1080, days: [0], platforms: %w[twitter], team:)
      outsider = member

      open_to = lambda do |user|
        get "#{base}/posting_windows", headers: auth_headers_for(user)
        response.parsed_body["data"].first["attributes"]["open_to_you"]
      end

      expect([open_to.call(outsider), open_to.call(admin)]).to eq([false, true])
    end

    it "is closed while the module is off" do
      allow(FeatureFlagService).to receive(:evaluate).and_return({})

      get "#{base}/posting_windows", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "open slots" do
    let(:account) { create(:social_account, workspace: workspace, user: member) }

    before { window! }

    it "lists the caller's slots and the next one" do
      get "#{base}/posting_slots", params: { from: monday.iso8601, to: (monday + 1).iso8601, social_account_ids: [account.id] },
                                   headers: auth_headers_for(member)
      expect(json["data"].pluck("at")).to eq([at("9:30"), at("11:00"), at("9:30", day: monday + 1), at("11:00", day: monday + 1)].map(&:iso8601))

      get "#{base}/posting_slots/next", params: { social_account_ids: [account.id] }, headers: auth_headers_for(member)
      expect(json.dig("data", "window_name")).to eq("Morning")
    end

    it "lets only admins ask for someone else's slots" do
      get "#{base}/posting_slots", params: { author_id: admin.id }, headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)

      get "#{base}/posting_slots", params: { author_id: member.id }, headers: auth_headers_for(admin)
      expect(response).to have_http_status(:ok)
    end
  end

  # Spec 8.5: warn schedules with a warning; admins_only refuses non-admins with
  # 403; block refuses everyone with 422.
  describe "scheduling outside a window" do
    let(:outside) { at("20:00").iso8601 }
    let(:inside) { at("11:00").iso8601 }

    before { window! }

    # Schedules one post through a path, for the person on their own LinkedIn account.
    def schedule(path, user, time)
      account = create(:social_account, workspace: workspace, user: user)
      headers = auth_headers_for(user)
      case path
      when "Compose"
        post "#{base}/social_posts", params: { social_account_ids: [account.id], content: "Hi", scheduled_for: time }, headers: headers
      when "Drafts"
        draft = create(:draft, workspace: workspace, user: user)
        post "#{base}/drafts/#{draft.id}/schedule", params: { social_account_id: account.id, scheduled_for: time }, headers: headers
      when "a new calendar post"
        post "#{base}/calendar_events", headers: headers, as: :json,
                                        params: { calendar_event: { title: "Hi", content: "Hi", platform: "linkedin",
                                                                    social_account_id: account.id, scheduled_for: time } }
      when "a moved calendar post"
        event = create(:calendar_event, workspace: workspace, user: user, social_account: account, content: "Hi", scheduled_for: at("9:30"))
        patch "#{base}/calendar_events/#{event.id}", params: { calendar_event: { scheduled_for: time } }, headers: headers, as: :json
      end
    end

    def policy!(name)
      Posting::Settings.new(workspace).update!(outside_window_policy: name)
    end

    def warnings = json.dig("meta", "warnings")

    ["Compose", "Drafts", "a new calendar post", "a moved calendar post"].each do |path|
      context "with #{path}" do
        it "warns everyone under warn" do
          [member, admin].each do |user|
            schedule(path, user, outside)
            expect(response).to have_http_status(:success)
            expect(warnings).to contain_exactly(include("code" => "outside_posting_window",
                                                        "message" => Posting::WindowCheck::WARNING_TEXT))
          end
        end

        it "sends posted_outside_window with the policy and role, and nothing for a time inside" do
          allow(PosthogService).to receive(:capture)

          schedule(path, member, outside)
          expect(PosthogService).to have_received(:capture).with(
            hash_including(event: "posted_outside_window",
                           properties: hash_including(policy: "warn", role: "member", workspace_id: workspace.id))
          ).once

          schedule(path, member, inside)
          expect(PosthogService).to have_received(:capture).with(hash_including(event: "posted_outside_window")).once
        end

        it "refuses members with 403 and warns admins under admins_only" do
          policy!("admins_only")

          schedule(path, member, outside)
          expect(response).to have_http_status(:forbidden)
          expect(json.dig("error", "code")).to eq("OUTSIDE_POSTING_WINDOW")

          schedule(path, admin, outside)
          expect(response).to have_http_status(:success)
          expect(warnings.pluck("code")).to eq(["outside_posting_window"])
        end

        it "refuses everyone with 422 under block, but not a time inside a window" do
          policy!("block")

          [member, admin].each do |user|
            schedule(path, user, outside)
            expect(response).to have_http_status(:unprocessable_content)
            expect(json.dig("error", "code")).to eq("OUTSIDE_POSTING_WINDOW")
          end

          schedule(path, member, inside)
          expect(response).to have_http_status(:success)
          expect(warnings).to eq([])
        end
      end
    end

    it "allows any time when no windows are set" do
      PostingWindow.delete_all
      policy!("block")

      schedule("Compose", member, outside)
      expect(response).to have_http_status(:created)
      expect(warnings).to eq([])
    end

    it "does not check posts that publish now" do
      policy!("block")
      account = create(:social_account, workspace: workspace, user: member)

      post "#{base}/social_posts", params: { social_account_ids: [account.id], content: "Hi" }, headers: auth_headers_for(member)
      expect(response).to have_http_status(:created)
    end

    it "schedules a draft at the next open slot" do
      account = create(:social_account, workspace: workspace, user: member)
      draft = create(:draft, workspace: workspace, user: member)

      post "#{base}/drafts/#{draft.id}/schedule", params: { social_account_id: account.id, at: "next_open_slot" },
                                                  headers: auth_headers_for(member)

      expect(response).to have_http_status(:created)
      expect(Time.zone.parse(json.dig("data", "scheduled_for")).in_time_zone(tz).strftime("%H:%M")).to be_in(%w[09:30 11:00])
      expect(warnings).to eq([])
    end

    it "counts a next open slot asked for with an API key as used through MCP" do
      allow(PosthogService).to receive(:capture)
      put_on_plan(workspace, "team")
      account = create(:social_account, workspace: workspace, user: member)
      draft = create(:draft, workspace: workspace, user: member)
      token = ApiKey.generate_for(member, name: "MCP")[:token]

      post "#{base}/drafts/#{draft.id}/schedule", params: { social_account_id: account.id, at: "next_open_slot" },
                                                  headers: { "X-API-Key" => token }

      expect(response).to have_http_status(:created), response.body
      expect(PosthogService).to have_received(:capture).with(
        hash_including(event: "next_open_slot_used", properties: hash_including(surface: "mcp", plan: "Team"))
      )
    end
  end
end
