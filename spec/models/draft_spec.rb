# frozen_string_literal: true

require "rails_helper"

RSpec.describe Draft, type: :model do
  describe "validations" do
    it { is_expected.to validate_presence_of(:content) }
    it { is_expected.to validate_length_of(:content).is_at_most(10_000) }
    it { is_expected.to validate_inclusion_of(:platform).in_array(Draft::PLATFORMS).allow_blank }
  end

  describe "associations" do
    it { is_expected.to belong_to(:workspace) }
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:campaign).optional }
  end

  describe "factory" do
    it "produces a valid draft" do
      draft = build(:draft)
      expect(draft).to be_valid
    end
  end

  describe "scopes" do
    let(:workspace) { create(:workspace) }
    let(:user) { workspace.owner }

    it ".scheduled returns drafts with scheduled_for set" do
      scheduled = create(:draft, workspace: workspace, user: user, scheduled_for: 1.day.from_now)
      _unscheduled = create(:draft, workspace: workspace, user: user, scheduled_for: nil)

      expect(Draft.scheduled).to include(scheduled)
      expect(Draft.scheduled.count).to eq(1)
    end

    it ".unscheduled returns drafts without scheduled_for" do
      _scheduled = create(:draft, workspace: workspace, user: user, scheduled_for: 1.day.from_now)
      unscheduled = create(:draft, workspace: workspace, user: user, scheduled_for: nil)

      expect(Draft.unscheduled).to include(unscheduled)
      expect(Draft.unscheduled.count).to eq(1)
    end

    it ".by_platform filters by platform" do
      linkedin = create(:draft, workspace: workspace, user: user, platform: "linkedin")
      _twitter = create(:draft, workspace: workspace, user: user, platform: "twitter")

      expect(Draft.by_platform("linkedin")).to include(linkedin)
      expect(Draft.by_platform("linkedin").count).to eq(1)
    end

    it ".upcoming returns future scheduled drafts in ascending order" do
      future = create(:draft, workspace: workspace, user: user, scheduled_for: 2.days.from_now)
      closer = create(:draft, workspace: workspace, user: user, scheduled_for: 1.day.from_now)
      _past = create(:draft, workspace: workspace, user: user, scheduled_for: 1.day.ago)

      upcoming = Draft.upcoming
      expect(upcoming).to eq([closer, future])
    end
  end
end
