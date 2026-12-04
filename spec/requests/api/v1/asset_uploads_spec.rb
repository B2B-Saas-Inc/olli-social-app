# frozen_string_literal: true

require "rails_helper"

# Authorization runs before anything reads the upload, so a refused content type
# answers 422 and a caller who may not create assets gets the same refusal
# whatever they send.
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

  it "answers 401 without authentication" do
    expect { post_asset(asset_params(disallowed_type), headers: {}) }.not_to change(Asset, :count)

    expect(response).to have_http_status(:unauthorized)
  end
end
