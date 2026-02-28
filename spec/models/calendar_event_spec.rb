# frozen_string_literal: true

require "rails_helper"

RSpec.describe CalendarEvent, type: :model do
  let(:workspace) { create(:workspace) }
  let(:user)      { create(:user) }

  describe "associations" do
    it { is_expected.to belong_to(:integration).optional }
  end

  describe "validations" do
    it "accepts valid author_type values" do
      event = build(:calendar_event, workspace: workspace, user: user, author_type: "personal")
      expect(event).to be_valid
    end

    it "rejects invalid author_type" do
      event = build(:calendar_event, workspace: workspace, user: user, author_type: "robot")
      expect(event).not_to be_valid
    end

    it "allows nil author_type" do
      event = build(:calendar_event, workspace: workspace, user: user, author_type: nil)
      expect(event).to be_valid
    end
  end
end
