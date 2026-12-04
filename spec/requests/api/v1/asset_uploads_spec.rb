# frozen_string_literal: true

require "rails_helper"

# Authorization runs before anything reads the upload, so a refused content type
# answers 422 and a caller who may not write assets gets the same refusal
# whatever they send. Creating and updating refuse the same files.
RSpec.describe "Asset uploads", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:path) { "/v1/workspaces/#{workspace.id}/assets" }
  let(:allowed_type) { "text/plain" }
  let(:disallowed_type) { "application/x-msdownload" }

  def upload(content_type)
    Rack::Test::UploadedFile.new(StringIO.new("contents"), content_type, original_filename: "upload.bin")
  end

  def post_asset(asset, headers: auth_headers_for(user))
    post path, params: { asset: asset }, headers: headers
  end

  def asset_params(content_type)
    { name: "Upload", asset_type: "document", file: upload(content_type) }
  end

  def create_asset
    post_asset(asset_params(allowed_type))
    Asset.find(response.parsed_body.dig("data", "id"))
  end

  # The signed ID of a stored file the allowlist never saw. Active Storage would
  # attach it if the string reached the model.
  def stored_signed_id
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new("MZ"), filename: "stored.exe").signed_id
  end

  # Values of asset[file] that are not an upload.
  def non_uploads
    ["not a file", stored_signed_id, { name: "upload.bin" }, ["upload.bin"]]
  end

  def expect_error(status, message = nil)
    expect(response).to have_http_status(status)
    expect(response.parsed_body.dig("error", "message")).to eq(message) if message
  end

  it "creates an asset for an allowed content type" do
    expect { post_asset(asset_params(allowed_type)) }.to change(Asset, :count).by(1)

    expect(response).to have_http_status(:created)
    asset = Asset.order(:created_at).last
    expect(asset).to have_attributes(workspace_id: workspace.id, uploaded_by_id: user.id, file_format: allowed_type)
    expect(asset.file).to be_attached
  end

  it "refuses a disallowed content type with 422" do
    expect { post_asset(asset_params(disallowed_type)) }.not_to change(Asset, :count)

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "message")).to eq("File type #{disallowed_type} is not allowed.")
  end

  it "refuses an unknown asset_type with 422" do
    expect { post_asset(asset_params(allowed_type).merge(asset_type: "unknown")) }.not_to change(Asset, :count)

    expect_error(:unprocessable_content)
    expect(response.parsed_body.dig("error", "details")).to eq(["Asset type is not included in the list"])
  end

  it "refuses an asset[file] that is not an upload with 422" do
    non_uploads.each do |file|
      expect { post_asset(asset_params(allowed_type).merge(file: file)) }.not_to change(Asset, :count)

      expect_error(:unprocessable_content, "asset[file] must be an uploaded file.")
    end
  end

  it "refuses an asset that is not an object with 400" do
    ["not a hash", ["not a hash"], "", nil].each do |payload|
      expect { post_asset(payload) }.not_to change(Asset, :count)

      expect_error(:bad_request)
    end
  end

  describe "updating an asset" do
    let!(:asset) { create_asset }
    let(:asset_path) { "#{path}/#{asset.id}" }
    let(:replacement) do
      Rack::Test::UploadedFile.new(StringIO.new("a,b\n1,2\n"), "text/csv", original_filename: "replacement.csv")
    end

    def patch_asset(payload, headers: auth_headers_for(user))
      patch asset_path, params: { asset: payload }, headers: headers
    end

    def patch_json(payload)
      patch asset_path, params: { asset: payload }, headers: auth_headers_for(user), as: :json
    end

    def expect_unchanged(&)
      blob_id = asset.file.blob.id
      attributes = asset.reload.attributes

      expect(&).not_to change(ActiveStorage::Blob, :count)

      expect(asset.reload.attributes).to eq(attributes)
      expect(asset.file.blob.id).to eq(blob_id)
    end

    it "replaces the file and records its size and format" do
      patch_asset({ file: replacement })

      expect(response).to have_http_status(:ok)
      expect(asset.reload).to have_attributes(file_size_bytes: 8, file_format: "text/csv")
      expect(asset.file.filename.to_s).to eq("replacement.csv")
      expect(response.parsed_body.dig("data", "attributes")).to include("file_size_bytes" => 8, "file_format" => "text/csv")
    end

    it "keeps the file, its size and its format when no file is sent" do
      expect { patch_json({ name: "Renamed" }) }.not_to(change { asset.reload.file.blob.id })

      expect(response).to have_http_status(:ok)
      expect(asset).to have_attributes(name: "Renamed", file_size_bytes: 8, file_format: allowed_type)
    end

    [nil, ""].each do |blank|
      it "removes the file, its size and its format when asset[file] is #{blank.inspect}" do
        patch_json({ file: blank })

        expect(response).to have_http_status(:ok)
        expect(asset.reload).to have_attributes(file_size_bytes: nil, file_format: nil)
        expect(asset.file).not_to be_attached
      end
    end

    it "refuses a disallowed content type with 422" do
      expect_unchanged { patch_asset({ name: "Renamed", file: upload(disallowed_type) }) }

      expect_error(:unprocessable_content, "File type #{disallowed_type} is not allowed.")
    end

    it "refuses an asset[file] that is not an upload with 422" do
      non_uploads.each do |file|
        expect_unchanged { patch_json({ name: "Renamed", file: file }) }

        expect_error(:unprocessable_content, "asset[file] must be an uploaded file.")
      end
    end

    it "refuses an unknown asset_type with 422, and stores no file sent with it" do
      expect_unchanged { patch_asset({ asset_type: "unknown", file: replacement }) }

      expect_error(:unprocessable_content)
      expect(response.parsed_body.dig("error", "details")).to eq(["Asset type is not included in the list"])
    end

    it "refuses an asset that is not an object with 400" do
      ["not a hash", ["not a hash"], "", nil].each do |payload|
        expect_unchanged { patch_json(payload) }

        expect_error(:bad_request)
      end
    end

    it "answers 403 to a member who did not upload it, whatever they send" do
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace)

      payloads = [{ file: upload(allowed_type) }, { file: upload(disallowed_type) }, { file: "not a file" }, "not a hash"]

      bodies = payloads.map do |payload|
        expect_unchanged { patch_asset(payload, headers: auth_headers_for(member)) }

        expect(response).to have_http_status(:forbidden)
        response.parsed_body
      end

      expect(bodies.uniq.size).to eq(1)
    end
  end

  context "when the caller is not a member of the workspace" do
    let(:headers) { auth_headers_for(create(:user)) }

    it "answers 404 for an allowed and a disallowed content type alike" do
      bodies = [allowed_type, disallowed_type].map do |content_type|
        expect { post_asset(asset_params(content_type), headers: headers) }.not_to change(Asset, :count)

        expect(response).to have_http_status(:not_found)
        response.parsed_body
      end

      expect(bodies.uniq.size).to eq(1)
    end
  end

  # An inactive or pending membership still resolves the workspace, so the
  # policy is what refuses these callers.
  %i[inactive pending].each do |status|
    context "when the caller's membership is #{status}" do
      let(:caller) { create(:user) }
      let(:headers) { auth_headers_for(caller) }

      before { create(:workspace_membership, status, user: caller, workspace: workspace) }

      it "answers 403 whatever they send" do
        payloads = [
          asset_params(allowed_type),
          asset_params(disallowed_type),
          asset_params(allowed_type).merge(asset_type: "unknown"),
          { name: "Upload", file: "not a file" },
          "not a hash",
          nil
        ]

        bodies = payloads.map do |payload|
          expect { post_asset(payload, headers: headers) }.not_to change(Asset, :count)

          expect(response).to have_http_status(:forbidden)
          response.parsed_body
        end

        expect(bodies.uniq.size).to eq(1)
      end
    end
  end

  # Active Storage stores the type it reads from the bytes and filename, so a
  # file may declare an allowed type and be something else.
  describe "the detected content type" do
    docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    xlsx = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    pptx = "application/vnd.openxmlformats-officedocument.presentationml.presentation"

    # The first bytes of each kind of file.
    exe = "MZ\x90\x00\x03\x00\x00\x00\x04\x00\x00\x00\xFF\xFF\x00\x00".b
    elf = "\x7FELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x3E\x00".b
    html = "<!DOCTYPE html>\n<html><script>alert(1)</script></html>\n"
    zip = "PK\x03\x04\x14\x00\x00\x00\x08\x00".b
    ole = "\xD0\xCF\x11\xE0\xA1\xB1\x1A\xE1".b + ("\x00".b * 504)
    png = "\x89PNG\r\n\x1A\n\x00\x00\x00\rIHDR".b
    mp4 = "\x00\x00\x00\x20ftypisom\x00\x00\x02\x00".b
    mov = "\x00\x00\x00\x14ftypqt  \x00\x00\x02\x00".b
    webm = "\x1A\x45\xDF\xA3\x9F\x42\x82\x84webm".b
    svg = "<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>\n"

    spoofed = [
      ["evil.exe", "image/png", exe, "application/x-dosexec"],
      ["photo.png", "image/png", exe, "application/x-msdownload"],
      ["tool.bin", "text/plain", elf, "application/x-elf"],
      ["page.html", "text/plain", html, "text/html"],
      ["page.txt", "text/plain", html, "text/html"],
      ["run.sh", "text/plain", "#!/bin/sh\necho hi\n", "application/x-sh"],
      ["app.jar", "text/plain", zip, "application/java-archive"],
      ["setup.msi", "application/msword", ole, "application/x-ole-storage"],
      ["unnamed", "application/msword", ole, "application/x-ole-storage"],
      ["macros.docm", docx, zip, "application/vnd.ms-word.document.macroenabled.12"],
      ["letter.doc", "application/msword", "{\\rtf1 hi}", "application/rtf"],
      ["export.xls", "application/vnd.ms-excel", "<?xml version=\"1.0\"?><Workbook/>", "application/xml"]
    ]

    # name, declared type, bytes, stored type
    legitimate = [
      ["notes.md", "text/plain", "# Notes\n", "text/markdown"],
      ["app.log", "text/plain", "INFO started\n", "text/x-log"],
      ["data.json", "text/plain", "{\"a\":1}\n", "application/json"],
      ["config.yml", "text/plain", "a: 1\n", "text/x-yaml"],
      ["data.xml", "text/plain", "<?xml version=\"1.0\"?>\n<a/>\n", "application/xml"],
      ["captions.vtt", "text/plain", "WEBVTT\n", "text/vtt"],
      ["captions.srt", "text/plain", "1\n00:00:00,000 --> 00:00:01,000\nHi\n", "application/x-subrip"],
      ["invite.ics", "text/plain", "BEGIN:VCALENDAR\nEND:VCALENDAR\n", "text/calendar"],
      ["card.vcf", "text/plain", "BEGIN:VCARD\nEND:VCARD\n", "text/vcard"],
      ["letter.rtf", "text/plain", "{\\rtf1 hi}", "application/rtf"],
      ["letter.odt", "text/plain", zip, "application/vnd.oasis.opendocument.text"],
      ["sheet.ods", "text/plain", zip, "application/vnd.oasis.opendocument.spreadsheet"],
      ["data.csv", "text/plain", "a,b\n1,2\n", "text/csv"],
      ["data.csv", "text/csv", "a,b\n1,2\n", "text/csv"],
      ["data.csv", "application/vnd.ms-excel", "a,b\n1,2\n", "application/vnd.ms-excel"],
      ["letter.doc", "application/msword", ole, "application/x-ole-storage"],
      ["LETTER.DOC", "application/msword", ole, "application/x-ole-storage"],
      ["template.dot", "application/msword", ole, "application/x-ole-storage"],
      ["locked.docx", docx, ole, "application/x-ole-storage"],
      ["locked.xlsx", xlsx, ole, "application/x-ole-storage"],
      ["locked.pptx", pptx, ole, "application/x-ole-storage"],
      ["sheet.xls", "application/vnd.ms-excel", ole, "application/vnd.ms-excel"],
      ["deck.ppt", "application/vnd.ms-powerpoint", ole, "application/vnd.ms-powerpoint"],
      ["letter.docx", docx, zip, docx],
      ["sheet.xlsx", xlsx, zip, xlsx],
      ["deck.pptx", pptx, zip, pptx],
      ["photo.png", "image/png", png, "image/png"],
      ["photo.jpg", "image/jpeg", png, "image/png"],
      ["logo.svg", "image/svg+xml", svg, "image/svg+xml"],
      ["clip.mp4", "video/mp4", mp4, "video/mp4"],
      ["clip.mov", "video/quicktime", mov, "video/quicktime"],
      ["clip.webm", "video/webm", webm, "video/webm"]
    ]

    def named_upload(name, content_type, bytes)
      Rack::Test::UploadedFile.new(StringIO.new(bytes), content_type, true, original_filename: name)
    end

    legitimate.each do |name, declared, bytes, stored|
      it "accepts #{name} declared as #{declared} and stores it as #{stored}" do
        post_asset({ name: "Upload", asset_type: "document", file: named_upload(name, declared, bytes) })

        expect(response).to have_http_status(:created)
        asset = Asset.find(response.parsed_body.dig("data", "id"))
        expect(asset).to have_attributes(file_format: stored, file_size_bytes: bytes.bytesize)
        expect(asset.file.download.b).to eq(bytes.b)
      end
    end

    spoofed.each do |name, declared, bytes, detected|
      it "refuses #{name} declared as #{declared} with 422" do
        file = named_upload(name, declared, bytes)

        expect { post_asset({ name: "Upload", asset_type: "document", file: file }) }
          .not_to(change { [Asset.count, ActiveStorage::Blob.count] })

        expect_error(:unprocessable_content, "File type #{detected} is not allowed.")
      end

      it "refuses to replace a file with #{name} declared as #{declared}" do
        asset = create_asset
        blob_id = asset.file.blob.id
        attributes = asset.reload.attributes
        file = named_upload(name, declared, bytes)

        expect { patch "#{path}/#{asset.id}", params: { asset: { file: file } }, headers: auth_headers_for(user) }
          .not_to change(ActiveStorage::Blob, :count)

        expect_error(:unprocessable_content, "File type #{detected} is not allowed.")
        expect(asset.reload.attributes).to eq(attributes)
        expect(asset.file.blob.id).to eq(blob_id)
      end
    end

    it "replaces a file with one whose detected type differs and is allowed" do
      asset = create_asset
      file = named_upload("notes.md", "text/plain", "# Notes\n")

      patch "#{path}/#{asset.id}", params: { asset: { file: file } }, headers: auth_headers_for(user)

      expect(response).to have_http_status(:ok)
      expect(asset.reload.file_format).to eq("text/markdown")
    end
  end

  it "answers 401 without authentication" do
    expect { post_asset(asset_params(disallowed_type), headers: {}) }.not_to change(Asset, :count)

    expect(response).to have_http_status(:unauthorized)
  end
end
