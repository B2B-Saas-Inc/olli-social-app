# frozen_string_literal: true

require "rails_helper"

RSpec.describe Recurring::PostMetricsSyncAllJob do
  include ActiveJob::TestHelper

  it "queues a sync for each workspace with a scheduled network, and none for X alone" do
    with_bluesky = create(:integration, platform: "bluesky")
    create(:integration, platform: "twitter")
    create(:integration, platform: "youtube", status: :inactive)

    described_class.perform_now

    expect(PostMetricsSyncJob).to have_been_enqueued.exactly(:once)
    expect(PostMetricsSyncJob).to have_been_enqueued.with(with_bluesky.workspace_id)
  end
end
