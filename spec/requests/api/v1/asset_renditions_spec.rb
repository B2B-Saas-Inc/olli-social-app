# frozen_string_literal: true

require "rails_helper"

# Videos of the same content in different sizes merge into one Library asset.
RSpec.describe "Asset sizes", type: :request do
  include ActiveJob::TestHelper

  let(:owner) { create(:user) }
  let(:workspace) { create(:workspace, owner: owner) }
  let(:wide) { video_asset(workspace, owner) }
  let(:square) { video_asset(workspace, owner) }
  let(:tall) { video_asset(workspace, owner) }
  let(:base) { "/v1/workspaces/#{workspace.id}/assets" }

  def merge(main, *others, as: owner)
    post "#{base}/#{main.id}/renditions", params: { asset_ids: others.map(&:id) }, headers: auth_headers_for(as)
  end

  def body
    response.parsed_body
  end

  it "merges videos into the main one and lists only the main one" do
    merge(wide, square, tall)

    expect(response).to have_http_status(:ok)
    sizes = body.dig("data", "attributes", "renditions")
    expect(sizes.map { |size| size.values_at("id", "main") }).to eq([[wide.id, true], [square.id, false], [tall.id, false]])
    expect([square, tall].map { |size| size.reload.rendition_of_id }).to all(eq(wide.id))

    get base, headers: auth_headers_for(owner)
    expect(body["data"].map { |asset| [asset["id"], asset.dig("attributes", "renditions").size] }).to eq([[wide.id, 3]])
  end

  it "still shows a size by id, with its group" do
    merge(wide, square)
    get "#{base}/#{square.id}", headers: auth_headers_for(owner)

    expect(body.dig("data", "attributes", "rendition_of_id")).to eq(wide.id)
    expect(body.dig("data", "attributes", "renditions").pluck("id")).to eq([wide.id, square.id])
  end

  it "moves the sizes of a merged group along with it" do
    merge(square, tall)
    merge(wide, square)

    expect(wide.reload.sizes.ids).to contain_exactly(square.id, tall.id)
  end

  it "refuses images, a size as the target, itself, and too many sizes" do
    merge(wide, image_asset(workspace, owner))
    expect([response.status, body.dig("error", "message")]).to eq([422, "Only videos with a file can be merged."])

    merge(wide, wide)
    expect(body.dig("error", "message")).to eq("A video can't be merged into itself.")

    merge(wide, square)
    merge(square, tall)
    expect(body.dig("error", "message")).to eq("Choose the main video of the group to merge into.")

    extra = Array.new(Asset::MAX_SIZES - 1) { video_asset(workspace, owner) }
    merge(wide, *extra)
    expect(body.dig("error", "message")).to match(/at most 6 sizes/)
    expect(wide.reload.sizes.count).to eq(1)
  end

  it "does not merge videos from another workspace" do
    other = create(:workspace)
    foreign = video_asset(other, other.owner)
    merge(wide, foreign)

    expect(response).to have_http_status(:not_found)
    expect(foreign.reload.rendition_of_id).to be_nil
  end

  it "only lets someone who may edit every video merge them" do
    member = member_of(workspace)
    mine = video_asset(workspace, member)
    merge(mine, wide, as: member)

    expect(response).to have_http_status(:forbidden)
    expect(wide.reload.rendition_of_id).to be_nil
  end

  it "splits a size back out and makes another size the main one" do
    merge(wide, square, tall)

    patch "#{base}/#{wide.id}/renditions/#{tall.id}", params: { main: true }, headers: auth_headers_for(owner)
    expect(body.dig("data", "id")).to eq(tall.id)
    expect([wide, square].map { |size| size.reload.rendition_of_id }).to all(eq(tall.id))
    expect(tall.reload.rendition_of_id).to be_nil

    delete "#{base}/#{tall.id}/renditions/#{square.id}", headers: auth_headers_for(owner)
    expect(square.reload.rendition_of_id).to be_nil
    expect(body.dig("data", "attributes", "renditions").pluck("id")).to eq([tall.id, wide.id])
  end

  it "deletes every size with the main video, unless one is on a waiting post" do
    merge(wide, square)
    post_event = create(:calendar_event, workspace: workspace, user: owner, media_asset: square)

    delete "#{base}/#{wide.id}", headers: auth_headers_for(owner)
    expect(response).to have_http_status(:unprocessable_content)
    expect(body.dig("error", "message")).to match(/A size of this video is attached to a scheduled post/)

    post_event.update_columns(status: CalendarEvent.statuses[:published])
    expect { delete "#{base}/#{wide.id}", headers: auth_headers_for(owner) }.to change(Asset, :count).by(-2)
  end

  describe "a Studio image stack" do
    let(:image) { image_asset(workspace, owner) }
    let!(:story) { image_asset(workspace, owner).tap { |asset| asset.update!(rendition_of_id: image.id) } }

    it "keeps images as sizes of an image, never of a video" do
      expect(image.reload.group).to eq([image, story])
      expect(story.update(rendition_of_id: wide.id)).to be(false)
      expect(story.errors[:rendition_of_id]).to include("must be an image in this workspace")
      expect(square.update(rendition_of_id: image.id)).to be(false)
      expect(square.errors[:rendition_of_id]).to include("must be a video in this workspace")
    end

    it "can make another image size the main one" do
      patch "#{base}/#{image.id}/renditions/#{story.id}", params: { main: true }, headers: auth_headers_for(owner)

      expect(body.dig("data", "id")).to eq(story.id)
      expect(image.reload.rendition_of_id).to eq(story.id)
    end
  end

  describe "covers" do
    let(:cover) { Rack::Test::UploadedFile.new(Rails.root.join("extension/icons/icon-16.png"), "image/png") }

    it "replaces the thumbnail with an uploaded cover and brings the first frame back when removed" do
      patch "#{base}/#{wide.id}", params: { asset: { cover: cover } }, headers: auth_headers_for(owner)

      expect(response).to have_http_status(:ok)
      expect(wide.reload).to have_attributes(thumbnail_kind: "cover", preview_status: "ready")
      expect(body.dig("data", "attributes", "thumbnail_url")).to be_present

      expect do
        patch "#{base}/#{wide.id}", params: { asset: { cover: "" } }, headers: auth_headers_for(owner)
      end.to have_enqueued_job(Assets::VideoPreviewJob).with(wide.id)
      expect(wide.reload).to have_attributes(thumbnail_kind: nil, preview_status: "pending", thumbnail: have_attributes(attached?: false))
    end

    it "refuses a cover that is not a JPEG, PNG or WebP image" do
      text = Rack::Test::UploadedFile.new(StringIO.new("hello"), "image/png", original_filename: "cover.png")
      patch "#{base}/#{wide.id}", params: { asset: { cover: text } }, headers: auth_headers_for(owner)

      expect(response).to have_http_status(:unprocessable_content)
      expect(wide.reload.thumbnail).not_to be_attached
    end
  end

  it "queues a preview when a video or link is added" do
    video = Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/landscape.mp4"), "video/mp4")
    expect do
      post base, params: { asset: { name: "Clip", asset_type: "video", file: video } }, headers: auth_headers_for(owner)
    end.to have_enqueued_job(Assets::VideoPreviewJob)

    expect do
      post base, params: { asset: { name: "Post", asset_type: "link", url: "https://example.com/a" } }, headers: auth_headers_for(owner)
    end.to have_enqueued_job(Assets::LinkPreviewJob)
    expect(Asset.order(:created_at).last.preview_status).to eq("pending")
  end
end
