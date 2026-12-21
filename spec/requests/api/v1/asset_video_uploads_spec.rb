# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Video uploads and imports", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:base) { "/v1/workspaces/#{workspace.id}/assets" }
  let(:headers) { auth_headers_for(user) }
  let(:mp4) { "\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".b + ("\x00".b * 64) }
  let(:checksum) { OpenSSL::Digest::MD5.base64digest(mp4) }
  let(:upload) { { filename: "m01.mp4", content_type: "video/mp4", byte_size: mp4.bytesize, checksum: checksum } }

  def start(params = upload, as: headers, path: base)
    post "#{path}/start_upload", params: { upload: params }, headers: as
  end

  def store(blob, bytes = mp4)
    blob.service.upload(blob.key, StringIO.new(bytes), checksum: blob.checksum)
  end

  def started_blob(bytes = mp4)
    start(upload.merge(byte_size: bytes.bytesize, checksum: OpenSSL::Digest::MD5.base64digest(bytes)))
    ActiveStorage::Blob.find_signed!(response.parsed_body.dig("data", "signed_id"))
  end

  def finish(signed_id, extra = {}, as: headers, path: base)
    post "#{path}/finish_upload", params: { signed_id: signed_id, **extra }, headers: as
  end

  describe "start_upload" do
    it "returns a signed ID and an address to upload the video to" do
      start

      expect(response).to have_http_status(:created)
      data = response.parsed_body["data"]
      expect(data).to include("signed_id", "url", "headers", "max_bytes" => 500.megabytes)
      expect(ActiveStorage::Blob.find_signed!(data["signed_id"]).metadata)
        .to include("workspace_id" => workspace.id, "user_id" => user.id)
    end

    it "refuses a file that is not an allowed video, too large, or without a checksum" do
      [upload.merge(content_type: "application/x-msdownload"), upload.merge(byte_size: 501.megabytes),
       upload.merge(byte_size: 0), upload.merge(checksum: "nope"), upload.merge(filename: "")].each do |bad|
        start(bad)
        expect(response).to have_http_status(:unprocessable_content)
      end
      expect(ActiveStorage::Blob.count).to eq(0)
    end
  end

  describe "finish_upload" do
    it "creates a video asset from the uploaded file" do
      blob = started_blob
      store(blob)

      expect { finish(blob.signed_id(expires_in: 1.hour), { name: "Launch", tags: %w[launch] }) }.to change(Asset, :count).by(1)

      expect(response).to have_http_status(:created)
      asset = Asset.order(:created_at).last
      expect(asset).to have_attributes(name: "Launch", asset_type: "video", tags: %w[launch], file_format: "video/mp4",
                                       file_size_bytes: mp4.bytesize, uploaded_by_id: user.id, workspace_id: workspace.id)
      expect(asset.file).to be_attached
    end

    it "names the asset after the file when no name is given" do
      blob = started_blob
      store(blob)
      finish(blob.signed_id(expires_in: 1.hour))

      expect(Asset.order(:created_at).last.name).to eq("m01")
    end

    it "refuses an upload that has not finished" do
      blob = started_blob

      expect { finish(blob.signed_id(expires_in: 1.hour)) }.not_to change(Asset, :count)
      expect(response.parsed_body.dig("error", "message")).to eq("The video has not finished uploading.")
    end

    it "deletes and refuses a file that is not a video, whatever it was declared as" do
      not_video = "MZ not a video".b
      blob = started_blob(not_video)
      store(blob, not_video)

      expect { finish(blob.signed_id(expires_in: 1.hour)) }.not_to change(Asset, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
    end

    it "refuses another user's upload, another workspace's, one already used, and a stored file that was never an upload" do
      blob = started_blob
      store(blob)
      signed = blob.signed_id(expires_in: 1.hour)
      other = create(:user)
      create(:workspace_membership, workspace: workspace, user: other, role: :admin)
      finish(signed, as: auth_headers_for(other))
      expect(response).to have_http_status(:unprocessable_content)

      other_workspace = create(:workspace, owner: user)
      finish(signed, path: "/v1/workspaces/#{other_workspace.id}/assets")
      expect(response).to have_http_status(:unprocessable_content)

      finish(signed)
      expect(response).to have_http_status(:created)
      finish(signed)
      expect(response).to have_http_status(:unprocessable_content)

      stored = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(mp4), filename: "x.mp4", content_type: "video/mp4")
      finish(stored.signed_id)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "import" do
    it "creates a pending video asset and queues the fetch" do
      expect { post "#{base}/import", params: { url: "https://cdn.example.com/m01.mp4", tags: %w[launch] }, headers: headers }
        .to change(Asset, :count).by(1).and have_enqueued_job(Assets::ImportJob)

      expect(response).to have_http_status(:accepted)
      expect(Asset.order(:created_at).last).to have_attributes(
        name: "m01.mp4", asset_type: "video", source_url: "https://cdn.example.com/m01.mp4", preview_status: "pending", tags: %w[launch]
      )
      expect(response.parsed_body.dig("data", "attributes", "file_url")).to be_nil
    end

    it "refuses a link that is not http or https" do
      expect { post "#{base}/import", params: { url: "file:///etc/passwd" }, headers: headers }.not_to change(Asset, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
