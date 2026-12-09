# frozen_string_literal: true

require "rails_helper"

RSpec.describe Assets::PreviewBackfill do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }

  def link(**attributes)
    workspace.assets.create!(name: "Link", asset_type: :link, url: "https://example.com", uploaded_by_id: owner.id, **attributes)
  end

  it "queues links and videos without a thumbnail, once" do
    waiting_link = link
    retry_link = link(preview_status: "failed")
    link(preview_status: "none")
    link(thumbnail_kind: "cover")
    link(preview_status: "pending", preview_checked_at: 5.minutes.ago)
    stuck_link = link(preview_status: "pending", preview_checked_at: 2.hours.ago)
    video = video_asset(workspace, owner)
    image_asset(workspace, owner)

    counts = described_class.call
    expect(counts).to eq("link" => 3, "video" => 1)
    [waiting_link, retry_link, stuck_link].each { |asset| expect(Assets::LinkPreviewJob).to have_been_enqueued.with(asset.id) }
    expect(Assets::VideoPreviewJob).to have_been_enqueued.with(video.id)

    clear_enqueued_jobs
    expect(described_class.call).to be_empty
  end
end
