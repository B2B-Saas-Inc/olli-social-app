# frozen_string_literal: true

require "rails_helper"

RSpec.describe RecurrenceSeries, type: :model do
  let(:workspace) { create(:workspace) }

  def build_series(attrs = {})
    described_class.new({ workspace: workspace, frequency: "weekly", interval: 1,
                          end_type: "after_occurrences", occurrences: 4 }.merge(attrs))
  end

  describe "validations" do
    it "is valid with full after_occurrences config" do
      expect(build_series).to be_valid
    end

    it "is valid with full by_date config" do
      s = build_series(end_type: "by_date", occurrences: nil, ends_on: 1.month.from_now.to_date)
      expect(s).to be_valid
    end

    it "requires frequency to be daily, weekly, or monthly" do
      expect(build_series(frequency: "hourly")).not_to be_valid
    end

    it "requires end_type to be after_occurrences or by_date" do
      expect(build_series(end_type: "never")).not_to be_valid
    end

    it "requires interval to be a positive integer" do
      expect(build_series(interval: 0)).not_to be_valid
      expect(build_series(interval: -1)).not_to be_valid
      expect(build_series(interval: 1.5)).not_to be_valid
    end

    context "when end_type is after_occurrences" do
      it "requires occurrences to be present" do
        expect(build_series(occurrences: nil)).not_to be_valid
      end

      it "requires occurrences >= 1" do
        expect(build_series(occurrences: 0)).not_to be_valid
      end

      it "requires occurrences <= 365" do
        expect(build_series(occurrences: 366)).not_to be_valid
      end

      it "requires ends_on to be null" do
        expect(build_series(ends_on: 1.month.from_now.to_date)).not_to be_valid
      end
    end

    context "when end_type is by_date" do
      def by_date_series(attrs = {})
        build_series({ end_type: "by_date", occurrences: nil,
                       ends_on: 1.month.from_now.to_date }.merge(attrs))
      end

      it "requires ends_on to be present" do
        expect(by_date_series(ends_on: nil)).not_to be_valid
      end

      it "requires occurrences to be null" do
        expect(by_date_series(occurrences: 4)).not_to be_valid
      end
    end
  end

  describe "associations" do
    it "deletes associated calendar_events when destroyed" do
      series = create(:recurrence_series, workspace: workspace)
      create(:calendar_event, workspace: workspace, user: workspace.owner,
                              recurrence_series: series, occurrence_index: 0)
      expect { series.destroy }.to change(CalendarEvent, :count).by(-1)
    end
  end
end
