# frozen_string_literal: true

require "rails_helper"

RSpec.describe RecurrenceExpansionService do
  let(:workspace)     { create(:workspace) }
  let(:scheduled_for) { Time.utc(2026, 4, 1, 9, 0, 0) }

  def series(attrs = {})
    build(:recurrence_series, { workspace: workspace }.merge(attrs))
  end

  def call(s, sf = scheduled_for)
    described_class.new(s, sf).call
  end

  describe "after_occurrences" do
    it "returns exactly N occurrences" do
      result = call(series(frequency: "daily", interval: 1, occurrences: 3))
      expect(result.length).to eq(3)
    end

    it "advances daily by interval days" do
      result = call(series(frequency: "daily", interval: 2, occurrences: 3))
      expect(result.map(&:to_date)).to eq([
                                            Date.new(2026, 4, 1),
                                            Date.new(2026, 4, 3),
                                            Date.new(2026, 4, 5)
                                          ])
    end

    it "advances weekly by interval weeks" do
      result = call(series(frequency: "weekly", interval: 1, occurrences: 3))
      expect(result.map(&:to_date)).to eq([
                                            Date.new(2026, 4, 1),
                                            Date.new(2026, 4, 8),
                                            Date.new(2026, 4, 15)
                                          ])
    end

    it "advances monthly by interval months" do
      result = call(series(frequency: "monthly", interval: 1, occurrences: 3))
      expect(result.map(&:to_date)).to eq([
                                            Date.new(2026, 4, 1),
                                            Date.new(2026, 5, 1),
                                            Date.new(2026, 6, 1)
                                          ])
    end

    it "clamps monthly to last day of month for Jan 31 (2025 is not a leap year)" do
      jan31 = Time.utc(2025, 1, 31, 9, 0, 0)
      result = call(series(frequency: "monthly", interval: 1, occurrences: 2), jan31)
      expect(result.map(&:to_date)).to eq([Date.new(2025, 1, 31), Date.new(2025, 2, 28)])
    end

    it "hard-caps at 365 occurrences regardless of requested count" do
      result = call(series(frequency: "daily", interval: 1, occurrences: 365))
      expect(result.length).to eq(365)
    end
  end

  describe "by_date" do
    it "includes occurrences whose to_date equals ends_on (last day included)" do
      s = build(:recurrence_series, :by_date, workspace: workspace,
                                              frequency: "daily", interval: 1, ends_on: Date.new(2026, 4, 1))
      result = call(s)
      expect(result.length).to eq(1)
      expect(result.first.to_date).to eq(Date.new(2026, 4, 1))
    end

    it "excludes occurrences whose to_date is after ends_on" do
      s = build(:recurrence_series, :by_date, workspace: workspace,
                                              frequency: "daily", interval: 1, ends_on: Date.new(2026, 4, 3))
      result = call(s)
      expect(result.map(&:to_date)).to eq([Date.new(2026, 4, 1), Date.new(2026, 4, 2), Date.new(2026, 4, 3)])
    end

    it "respects the 365 hard cap" do
      s = build(:recurrence_series, :by_date, workspace: workspace,
                                              frequency: "daily", interval: 1, ends_on: 400.days.from_now.to_date)
      result = call(s)
      expect(result.length).to eq(365)
    end
  end

  describe "minimum-occurrence guarantee" do
    it "returns [scheduled_for] when ends_on is before scheduled_for (safety net)" do
      s = build(:recurrence_series, :by_date, workspace: workspace,
                                              frequency: "daily", interval: 1, ends_on: Date.new(2026, 3, 31))
      result = call(s)
      expect(result).to eq([scheduled_for])
    end
  end

  describe "preserves time-of-day" do
    it "keeps the original time across all occurrences" do
      result = call(series(frequency: "daily", interval: 1, occurrences: 3))
      result.each { |dt| expect(dt.hour).to eq(9) }
    end
  end
end
