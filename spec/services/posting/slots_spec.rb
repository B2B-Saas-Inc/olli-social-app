# frozen_string_literal: true

require "rails_helper"

# The slot algorithm (spec 8.6) and phase 2's first acceptance check (18.1):
# overlaps, a full window passing on, team limits and the daylight-saving change.
RSpec.describe Posting::Slots do
  let(:workspace) { create(:workspace, time_zone: "America/New_York") }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:tz) { workspace.tz }
  let(:linkedin) { create(:social_account, workspace: workspace, user: member) }
  let(:other_linkedin) { create(:social_account, workspace: workspace, user: admin) }
  let(:x_account) { create(:social_account, workspace: workspace, user: member, platform_name: "twitter") }
  # Monday 4 January 2027, 8:00 AM in New York.
  let(:monday) { Date.new(2027, 1, 4) }
  let(:now) { tz.local(2027, 1, 4, 8, 0) }

  def window(name, from:, to:, days: (0..4).to_a, platforms: %w[linkedin twitter], **rest)
    create_window(name: name, start_minute: minute(from), end_minute: minute(to), days: days, platforms: platforms, **rest)
  end

  def create_window(**attributes)
    PostingWindow.create!(workspace: workspace, position: workspace.posting_windows.count, **attributes)
  end

  def minute(clock)
    hour, min = clock.split(":").map(&:to_i)
    (hour * 60) + min.to_i
  end

  def post_at(time, account: linkedin, status: :scheduled)
    create(:calendar_event, workspace: workspace, user: account.user, social_account: account, platform: account.platform,
                            content: "A post", scheduled_for: time, status: status)
  end

  def slots(on: monday, to: on, account_ids: [linkedin.id], author: member, at: now)
    described_class.new(workspace: workspace, account_ids: account_ids, author: author, now: at).call(from: on, to: to)
  end

  def clocks(list)
    list.map { |slot| slot[:at].in_time_zone(tz).strftime("%a %H:%M") }
  end

  describe "set times" do
    before { window("Morning", from: "9:00", to: "12:00", fixed_times: [minute("9:30"), minute("11:00"), minute("13:00")]) }

    it "offers each set time inside the window on the window's days, and ignores times outside its hours" do
      expect(clocks(slots(to: monday + 6))).to eq(%w[Mon Tue Wed Thu Fri].flat_map { |day| ["#{day} 09:30", "#{day} 11:00"] })
    end

    it "offers nothing on a past day, and on today only times from now rounded up to the next 15 minutes" do
      expect(slots(on: monday - 1, to: monday - 1)).to be_empty
      expect(clocks(slots(at: tz.local(2027, 1, 4, 9, 31)))).to eq(["Mon 11:00"])
      expect(clocks(slots(at: tz.local(2027, 1, 4, 10, 50)))).to eq(["Mon 11:00"])
      expect(slots(at: tz.local(2027, 1, 4, 11, 1))).to be_empty
    end

    it "drops a time closer than the minimum gap to a post on the same account" do
      post_at(tz.local(2027, 1, 4, 10, 40))

      expect(clocks(slots)).to eq(["Mon 09:30"])
    end

    it "counts the gap on the same account by default, and across the workspace when set" do
      post_at(tz.local(2027, 1, 4, 10, 40), account: other_linkedin)
      expect(clocks(slots)).to eq(["Mon 09:30", "Mon 11:00"])

      Posting::Settings.new(workspace).update!(min_gap_scope: "workspace")
      expect(clocks(slots)).to eq(["Mon 09:30"])
    end

    it "compares with every post when no account is given, as the calendar overview does" do
      post_at(tz.local(2027, 1, 4, 9, 0), account: other_linkedin)

      expect(clocks(slots(account_ids: nil, author: nil))).to eq(["Mon 11:00"])
    end

    it "ignores failed posts" do
      post_at(tz.local(2027, 1, 4, 11, 0), status: :failed)

      expect(clocks(slots)).to eq(["Mon 09:30", "Mon 11:00"])
    end
  end

  describe "spreading posts across a window" do
    before { window("Midday", from: "12:00", to: "15:00", timing_mode: "spread", max_posts: 2, min_gap_minutes: 60) }

    it "steps 15 minutes at a time and jumps by the window's gap after each slot, up to its limit" do
      expect(clocks(slots)).to eq(["Mon 12:00", "Mon 13:00"])
    end

    it "counts posts already in the window towards its limit and keeps both gaps from them" do
      post_at(tz.local(2027, 1, 4, 12, 30))

      expect(clocks(slots)).to eq(["Mon 13:30"])
    end

    it "starts from now on today" do
      expect(clocks(slots(at: tz.local(2027, 1, 4, 12, 50)))).to eq(["Mon 13:00", "Mon 14:00"])
    end
  end

  describe "overlapping windows" do
    it "gives a time to the window that starts first" do
      window("Morning", from: "9:00", to: "12:00", fixed_times: [minute("11:30")])
      window("Midday", from: "11:00", to: "14:00", timing_mode: "spread", max_posts: 3, min_gap_minutes: 60)

      expect(slots.map { |slot| [slot[:at].in_time_zone(tz).strftime("%H:%M"), slot[:window_name]] })
        .to eq([%w[11:30 Morning], %w[12:00 Midday], %w[13:00 Midday]])
    end

    it "breaks a tie on start time with the lower position" do
      window("Second", from: "9:00", to: "12:00", fixed_times: [minute("9:30")], position: 2)
      window("First", from: "9:00", to: "12:00", fixed_times: [minute("10:00")], position: 1)

      expect(slots.pluck(:window_name)).to eq(["First"])
    end

    it "leaves an overlap to the later window when the earlier one cannot take the post" do
      window("X only", from: "9:00", to: "12:00", platforms: %w[twitter], fixed_times: [minute("11:30")])
      window("Midday", from: "11:00", to: "14:00", fixed_times: [minute("11:30")])

      expect(slots.pluck(:window_name)).to eq(["Midday"])
    end
  end

  describe "a full window" do
    it "passes the post on to the next eligible window" do
      window("Morning", from: "9:00", to: "12:00", timing_mode: "spread", max_posts: 1)
      window("Midday", from: "12:00", to: "15:00", fixed_times: [minute("12:00")])
      post_at(tz.local(2027, 1, 4, 9, 0))

      found = described_class.new(workspace: workspace, account_ids: [linkedin.id], author: member, now: now).next_slot

      expect(found).to include(window_name: "Midday", at: tz.local(2027, 1, 4, 12, 0))
    end
  end

  describe "who and what a window takes" do
    let(:team) do
      Team.create!(workspace: workspace, name: "Leadership", creator: admin).tap do |leadership|
        leadership.team_memberships.create!(user: admin)
      end
    end

    before { window("Afternoon", from: "15:00", to: "18:00", fixed_times: [minute("16:30")], team: team, platforms: %w[twitter]) }

    it "offers a team's window only to the team and to admins" do
      expect(slots(account_ids: [x_account.id], author: member)).to be_empty

      team.team_memberships.create!(user: member)
      expect(clocks(slots(account_ids: [x_account.id], author: member))).to eq(["Mon 16:30"])

      outsider_admin = member_of(workspace, role: :admin)
      expect(clocks(slots(account_ids: [x_account.id], author: outsider_admin))).to eq(["Mon 16:30"])
    end

    it "offers a window only when every network of the post can post in it" do
      team.team_memberships.create!(user: member)

      expect(slots(account_ids: [linkedin.id])).to be_empty
      expect(slots(account_ids: [linkedin.id, x_account.id])).to be_empty
    end

    it "offers nothing from a window with no networks or no days" do
      window("Empty", from: "9:00", to: "12:00", fixed_times: [minute("10:00")], platforms: [])
      window("Never", from: "9:00", to: "12:00", fixed_times: [minute("10:00")], days: [])

      expect(slots).to be_empty
    end
  end

  describe "the daylight-saving change" do
    # New York leaves daylight saving on Sunday 1 November 2026 and returns to
    # it on Sunday 14 March 2027.
    before { window("Morning", from: "9:00", to: "12:00", days: (0..6).to_a, fixed_times: [minute("9:30")]) }

    it "keeps wall-clock times when the clocks go back" do
      found = slots(on: Date.new(2026, 10, 31), to: Date.new(2026, 11, 2), at: tz.local(2026, 10, 30, 8, 0))

      expect(found.map { |slot| slot[:at].in_time_zone(tz).strftime("%H:%M") }).to eq(%w[09:30 09:30 09:30])
      expect(found.map { |slot| slot[:at].utc.strftime("%H:%M") }).to eq(%w[13:30 14:30 14:30])
    end

    it "keeps wall-clock times when the clocks go forward" do
      found = slots(on: Date.new(2027, 3, 13), to: Date.new(2027, 3, 15), at: tz.local(2027, 3, 12, 8, 0))

      expect(found.map { |slot| slot[:at].in_time_zone(tz).strftime("%H:%M") }).to eq(%w[09:30 09:30 09:30])
      expect(found.map { |slot| slot[:at].utc.strftime("%H:%M") }).to eq(%w[14:30 13:30 13:30])
    end
  end

  it "offers nothing when no windows are set" do
    expect(slots(to: monday + 6)).to be_empty
  end
end
