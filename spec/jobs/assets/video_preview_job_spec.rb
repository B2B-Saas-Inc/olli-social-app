# frozen_string_literal: true

require "rails_helper"

# Runs the real ffmpeg and ffprobe, which the Docker image installs.
RSpec.describe Assets::VideoPreviewJob do
  let(:workspace) { create(:workspace) }

  def video(fixture)
    asset = workspace.assets.create!(name: fixture, asset_type: :video, uploaded_by_id: workspace.owner_id)
    asset.file.attach(io: Rails.root.join("spec/fixtures/files/#{fixture}").open, filename: fixture, content_type: "video/mp4")
    asset
  end

  before { skip "ffmpeg is not installed" unless Media::VideoFrame.available? }

  it "saves the first frame as a JPEG thumbnail and the shape on the file" do
    asset = video("portrait.mp4")
    described_class.perform_now(asset.id)

    asset.reload
    expect(asset).to have_attributes(thumbnail_kind: "first_frame", preview_status: "ready")
    expect(asset.thumbnail.blob.content_type).to eq("image/jpeg")
    expect(asset.thumbnail.download).to start_with("\xFF\xD8".b)
    expect(asset.dimensions).to include(width: 90, height: 160)
    expect(asset.dimensions[:duration]).to be_within(0.2).of(1.0)
  end

  it "keeps an uploaded cover" do
    asset = video("landscape.mp4")
    asset.update!(thumbnail_kind: "cover")
    described_class.perform_now(asset.id)

    expect(asset.reload.thumbnail).not_to be_attached
  end

  it "marks a file ffmpeg can't read as failed" do
    asset = workspace.assets.create!(name: "broken", asset_type: :video, uploaded_by_id: workspace.owner_id)
    asset.file.attach(io: StringIO.new("not a video"), filename: "broken.mp4", content_type: "video/mp4", identify: false)
    described_class.perform_now(asset.id)

    expect(asset.reload).to have_attributes(preview_status: "failed", thumbnail_kind: nil)
    expect(asset.thumbnail).not_to be_attached
  end
end
