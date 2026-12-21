# frozen_string_literal: true

require "rails_helper"

RSpec.describe Assets::ImportJob do
  let(:workspace) { create(:workspace) }
  let(:asset) do
    workspace.assets.create!(name: "m01", asset_type: :video, source_url: "https://cdn.example.com/m01.mp4", preview_status: "pending")
  end
  let(:mp4) { "\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".b }

  it "attaches the downloaded video and queues its preview" do
    fetcher = instance_double(VideoImport)
    allow(VideoImport).to receive(:new).and_return(fetcher)
    allow(fetcher).to receive(:fetch) do |_url, sink|
      sink.write(mp4)
      sink.rewind
      "video/mp4"
    end

    expect { described_class.perform_now(asset.id) }.to have_enqueued_job(Assets::VideoPreviewJob).with(asset.id)

    asset.reload
    expect(asset.file).to be_attached
    expect(asset).to have_attributes(file_format: "video/mp4", file_size_bytes: mp4.bytesize)
  end

  it "marks the asset failed when the link does not give a public video" do
    fetcher = instance_double(VideoImport)
    allow(VideoImport).to receive(:new).and_return(fetcher)
    allow(fetcher).to receive(:fetch).and_raise(PublicWebFetch::Unavailable)

    described_class.perform_now(asset.id)

    expect(asset.reload).to have_attributes(preview_status: "failed")
    expect(asset.file).not_to be_attached
  end
end
