# frozen_string_literal: true

require "rails_helper"

# Creating and updating a draft takes only the fields a draft has. Any other is
# refused by name: title, status, notes and media_url once answered 500.
RSpec.describe "Drafts create and update", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/drafts" }
  let(:extra_fields) { { title: "T", status: "ready", notes: "N", media_url: "https://example.test/a.png" } }
  let(:extra_message) { "Unknown draft fields: media_url, notes, status, title." }

  def send_draft(method, url, draft)
    public_send(method, url, params: { draft: draft }, headers: auth_headers_for(member), as: :json)
  end

  def expect_refusal(message)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["error"]).to eq("code" => "UNKNOWN_FIELDS", "message" => message)
  end

  describe "POST /v1/workspaces/:workspace_id/drafts" do
    let(:campaign) { create(:campaign, workspace: workspace) }

    # Every field the web and mobile clients send.
    it "saves the accepted fields" do
      send_draft :post, path, {
        content: "Hello", platform: "linkedin", campaign_id: campaign.id, media_asset_id: nil,
        media_items: [], variants: { linkedin: { content: "Only here", replies: [] } },
        link_settings: { shorten: false, skip: [] }, fit_media_sizes: false
      }

      expect(response).to have_http_status(:created)
      expect(Draft.sole).to have_attributes(content: "Hello", platform: "linkedin", campaign_id: campaign.id,
                                            fit_media_sizes: false, user_id: member.id)
    end

    it "refuses fields a draft does not have, naming them, and saves nothing" do
      expect { send_draft :post, path, extra_fields.merge(content: "Hello") }.not_to change(Draft, :count)

      expect_refusal(extra_message)
    end

    it "refuses a column the endpoint does not take" do
      send_draft :post, path, { content: "Hello", scheduled_for: 1.day.from_now.iso8601 }

      expect_refusal("Unknown draft fields: scheduled_for.")
    end
  end

  describe "PATCH /v1/workspaces/:workspace_id/drafts/:id" do
    let!(:draft) { create(:draft, workspace: workspace, user: member, content: "Before") }

    it "saves the accepted fields" do
      send_draft :patch, "#{path}/#{draft.id}", { content: "After", platform: "twitter" }

      expect(response).to have_http_status(:ok)
      expect(draft.reload).to have_attributes(content: "After", platform: "twitter")
    end

    it "refuses fields a draft does not have, naming them, and changes nothing" do
      send_draft :patch, "#{path}/#{draft.id}", extra_fields.merge(content: "After")

      expect_refusal(extra_message)
      expect(draft.reload.content).to eq("Before")
    end

    # The web and mobile clients update with PUT.
    it "answers PUT the same way" do
      send_draft :put, "#{path}/#{draft.id}", { title: "T" }

      expect_refusal("Unknown draft fields: title.")
    end
  end
end
