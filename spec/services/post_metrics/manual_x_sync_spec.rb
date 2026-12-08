# frozen_string_literal: true

require "rails_helper"

RSpec.describe PostMetrics::ManualXSync do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }

  def connect_x
    create(:social_account, workspace: workspace, user: user, platform_name: "twitter").integration
  end

  context "when the plan includes X", :x_on_plan do
    it "queues one sync and then refuses another until a day has passed" do
      integration = connect_x

      first = described_class.request(workspace)
      second = described_class.request(workspace)

      expect(first.status).to eq(:queued)
      expect(PostMetricsSyncJob).to have_been_enqueued.with(workspace.id, ["twitter"], [integration.id]).exactly(:once)
      expect(second.status).to eq(:too_soon)
      expect(second.next_sync_at).to be_within(1.minute).of(1.day.from_now)

      travel 25.hours do
        expect(described_class.request(workspace).status).to eq(:queued)
      end
    end

    it "says so when no X account is connected" do
      expect(described_class.request(workspace).status).to eq(:not_connected)
    end
  end

  it "refuses a workspace whose plan leaves X out, without claiming the day" do
    integration = connect_x

    expect(described_class.request(workspace).status).to eq(:not_on_plan)
    expect(integration.reload.last_sync_at).to be_nil
    expect(PostMetricsSyncJob).not_to have_been_enqueued
  end
end
