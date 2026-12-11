# frozen_string_literal: true

require "rails_helper"

# The avatar's posting-window tools and schedule_draft (spec 8.5, 13.2, 13.3).
# They allow and refuse what the endpoints do, through the same policy and
# services, and a time outside the windows under warn is shown to the person
# before they confirm (13.2 rule 4).
RSpec.describe Ai::AvatarToolRegistry, "#posting_tools" do
  include_context "with every module on"
  include_context "with an assistant chat"

  let(:workspace) { create(:workspace, time_zone: "America/New_York") }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:user) { member }
  let(:tz) { workspace.tz }
  let(:monday) { Time.current.in_time_zone(tz).to_date.next_occurring(:monday) + 7 }

  def run_tool(name, as: user, **args)
    described_class.registry_for(user: as, workspace: workspace, conversation: conversation, turn: turn).find(name).call(args)
  end

  def at(clock)
    hour, min = clock.split(":").map(&:to_i)
    tz.local(monday.year, monday.month, monday.day, hour, min)
  end

  def morning!
    PostingWindow.create!(workspace: workspace, name: "Morning", start_minute: 540, end_minute: 720, days: (0..4).to_a,
                          fixed_times: [570, 660], platforms: %w[linkedin twitter])
  end

  it "registers the tools in the schema the MCP reads, at schema 3.8.0 or later" do
    names = described_class.schema_definitions.map { |tool| tool.dig(:function, :name).to_s }

    expect(names).to include("get_posting_windows", "create_posting_window", "update_posting_window", "update_posting_settings",
                             "get_posting_slots", "get_next_posting_slot", "schedule_draft")
    expect(Gem::Version.new(described_class::SCHEMA_VERSION)).to be >= Gem::Version.new("3.8.0")
  end

  describe "windows" do
    it "lets admins add and change a window, reporting the warnings the endpoint gives" do
      morning!
      created = run_tool(:create_posting_window, as: admin, name: "Late", start_time: "11:00", end_time: "14:00",
                                                 days: %w[mon tue], platforms: %w[linkedin], fixed_times: %w[15:00])

      expect(created).to include(success: true)
      expect(created[:message]).to include("This overlaps Morning", "A set time falls outside these hours")
      expect(created[:posting_window]).to include(name: "Late", start_time: "11:00", end_time: "14:00", days: %w[mon tue])

      updated = run_tool(:update_posting_window, as: admin, posting_window_id: created.dig(:posting_window, :id), end_time: "16:00")
      expect(updated.dig(:posting_window, :sentence)).to start_with("11 AM to 4 PM, Mon, Tue. Posts go out at 3:00 PM")
    end

    it "refuses members' edits and bad times, as the endpoint does" do
      refused = run_tool(:create_posting_window, name: "Mine", start_time: "09:00", end_time: "10:00", days: %w[mon], platforms: %w[linkedin])
      expect(refused).to include(success: false, error: "Only a workspace admin can change posting windows.")

      backwards = run_tool(:create_posting_window, as: admin, name: "Odd", start_time: "10:00", end_time: "09:00",
                                                   days: %w[mon], platforms: %w[linkedin])
      expect(backwards).to include(success: false, error: "The end time is not after the start time.")
    end

    it "reads the windows and rules, and lets admins change the rules" do
      morning!

      expect(run_tool(:get_posting_windows)[:posting_windows].first[:sentence]).to start_with("9 AM to 12 PM, Mon to Fri.")
      expect(run_tool(:update_posting_settings, outside_window_policy: "block")).to include(success: false)
      expect(run_tool(:update_posting_settings, as: admin, outside_window_policy: "block")[:settings])
        .to include("outside_window_policy" => "block")
    end

    it "gives the caller's open slots and the next one" do
      morning!
      account = create(:social_account, workspace: workspace, user: member)

      found = run_tool(:get_posting_slots, from: monday.iso8601, to: monday.iso8601, social_account_ids: [account.id])
      expect(found[:slots].pluck(:at)).to eq([at("9:30").iso8601, at("11:00").iso8601])
      expect(run_tool(:get_next_posting_slot, social_account_ids: [account.id])[:slot]).to include(window: "Morning")
    end

    it "is closed while the module is off" do
      allow(FeatureFlagService).to receive(:evaluate).and_return({})

      expect(run_tool(:get_posting_windows)).to include(success: false, code: "module_disabled")
    end
  end

  describe "schedule_draft" do
    let!(:account) { create(:social_account, workspace: workspace, user: member, name: "Ada") }
    let(:draft) { workspace.drafts.create!(user: member, content: "Our news", platform: "linkedin") }

    before { morning! }

    def policy!(name)
      Posting::Settings.new(workspace).update!(outside_window_policy: name)
    end

    it "shows a time outside the windows to the person before they confirm under warn" do
      prepared = run_tool(:schedule_draft, draft_id: draft.id, scheduled_for: at("20:00").iso8601)

      expect(prepared).to include(success: true, confirmation_required: true, window_warning: Posting::WindowCheck::WARNING_TEXT)
      expect(prepared[:message]).to include("Nothing has been scheduled", "Tell the user this before they confirm")
      notice = show_preview
      expect(notice).to include("**Not scheduled yet.**", "**Outside your posting windows.**", "Reply **confirm** to schedule it")
      expect(CalendarEvent.count).to eq(0)
    end

    it "schedules it under warn once the person confirms, with the warning" do
      run_tool(:schedule_draft, draft_id: draft.id, scheduled_for: at("20:00").iso8601)
      show_preview

      done = confirm("confirm")
      expect(done).to include(success: true)
      expect(done[:warnings].pluck(:code)).to eq(["outside_posting_window"])
      expect(CalendarEvent.last).to have_attributes(scheduled_for: at("20:00"), status: "scheduled", social_account_id: account.id)
    end

    it "refuses a member under admins_only and everyone under block, before anything is prepared" do
      policy!("admins_only")
      expect(run_tool(:schedule_draft, draft_id: draft.id, scheduled_for: at("20:00").iso8601))
        .to include(success: false, code: "outside_posting_window")

      policy!("block")
      expect(run_tool(:schedule_draft, draft_id: draft.id, scheduled_for: at("20:00").iso8601))
        .to include(success: false, code: "outside_posting_window")
      expect(publishing.preview_notice).to be_nil
    end

    it "lets an admin schedule outside the windows under admins_only, with the warning" do
      policy!("admins_only")
      admins_account = create(:social_account, workspace: workspace, user: admin)
      admins_draft = workspace.drafts.create!(user: admin, content: "Admin news", platform: "linkedin")

      prepared = run_tool(:schedule_draft, as: admin, draft_id: admins_draft.id, social_account_id: admins_account.id,
                                           scheduled_for: at("20:00").iso8601)
      expect(prepared).to include(success: true, window_warning: Posting::WindowCheck::WARNING_TEXT)
    end

    it "schedules at the next open slot, with no warning" do
      prepared = run_tool(:schedule_draft, draft_id: draft.id, at: "next_open_slot")

      expect(prepared).to include(success: true)
      expect(prepared).not_to have_key(:window_warning)
      show_preview
      confirm("confirm")
      expect(CalendarEvent.last.scheduled_for.in_time_zone(tz).strftime("%H:%M")).to be_in(%w[09:30 11:00])
    end
  end
end
