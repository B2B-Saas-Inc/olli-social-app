# frozen_string_literal: true

require "rails_helper"

RSpec.describe Assets::SizeChoice do
  let(:workspace) { create(:workspace) }

  def sized(width, height)
    asset = video_asset(workspace, workspace.owner)
    asset.file.blob.update!(metadata: width ? { "width" => width, "height" => height } : {})
    asset
  end

  it "picks the shape nearest each network's, preferring the larger on a tie" do
    small_square = sized(720, 720)
    big_square = sized(1080, 1080)
    wide = sized(1920, 1080)
    portrait = sized(1080, 1350)
    group = [wide, small_square, big_square, portrait]

    expect(described_class.best_fit("linkedin", group)).to eq(big_square)
    expect(described_class.best_fit("instagram", group)).to eq(portrait)
    expect(described_class.best_fit("youtube", group)).to eq(wide)
    expect(described_class.best_fit("bluesky", group)).to be_nil
  end

  it "picks feed shapes for images: 4:5 on Instagram, never the 9:16 it refuses" do
    image = lambda do |width, height|
      asset = image_asset(workspace, workspace.owner)
      asset.file.blob.update!(metadata: { "width" => width, "height" => height })
      asset
    end
    square = image.call(1080, 1080)
    portrait = image.call(1080, 1350)
    story = image.call(1080, 1920)
    wide = image.call(1920, 1080)
    group = [square, portrait, story, wide]

    expect(described_class.best_fit("instagram", group)).to eq(portrait)
    expect(described_class.best_fit("facebook", group)).to eq(portrait)
    expect(described_class.best_fit("linkedin", group)).to eq(square)
    expect(described_class.best_fit("twitter", group)).to eq(wide)
    expect(described_class.best_fit("youtube", group)).to be_nil
  end

  it "skips sizes not yet measured and keeps a single video as it is" do
    unmeasured = sized(nil, nil)
    expect(described_class.best_fit("linkedin", [unmeasured])).to be_nil
    expect(described_class.pick("linkedin", unmeasured)).to eq(unmeasured)
  end
end
