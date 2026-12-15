# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Campaigns", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner)     { workspace.owner }
  let(:headers)   { auth_headers_for(owner) }
  let(:campaign)  { create(:campaign, workspace: workspace, creator: owner) }

  let!(:prompt) do
    ComposePrompt.create!(workspace: workspace, campaign: campaign, created_by: owner,
                          title: "Launch angle", body: "Write about the launch")
  end

  let!(:profile) do
    TrackedProfile.create!(workspace: workspace, campaign: campaign, added_by: owner,
                           profile_type: "influencer", display_name: "Vee")
  end

  describe "GET /v1/workspaces/:workspace_id/campaigns" do
    before do
      create(:campaign, workspace: workspace, creator: owner, title: "Spring launch", status: :active)
      create(:campaign, workspace: workspace, creator: owner, title: "Autumn launch", status: :draft)
    end

    it "counts the active campaigns across every page, for the page's state sentence" do
      get "/v1/workspaces/#{workspace.slug}/campaigns", params: { per_page: 1 }, headers: headers

      expect(response.parsed_body["data"].size).to eq(1)
      expect(response.parsed_body["meta"]).to include("total_count" => 3, "active_count" => 1)
    end

    it "searches titles by q, and by search, which the app sends" do
      %i[q search].each do |key|
        get "/v1/workspaces/#{workspace.slug}/campaigns", params: { key => "spring" }, headers: headers

        expect(response.parsed_body["data"].map { |c| c.dig("attributes", "title") }).to eq(["Spring launch"])
        expect(response.parsed_body["meta"]).to include("total_count" => 1, "active_count" => 1)
      end
    end
  end

  describe "DELETE /v1/workspaces/:workspace_id/campaigns/:id" do
    def delete_campaign
      delete "/v1/workspaces/#{workspace.slug}/campaigns/#{campaign.id}", headers: headers
    end

    it "deletes a campaign that a compose prompt and a tracked profile reference" do
      delete_campaign

      expect(response).to have_http_status(:ok)
      expect(Campaign.exists?(campaign.id)).to be(false)
    end

    it "keeps the prompt and lists it as a general workspace prompt" do
      delete_campaign

      expect(prompt.reload.campaign_id).to be_nil

      get "/v1/workspaces/#{workspace.slug}/compose_prompts", headers: headers
      expect(response.parsed_body["data"].pluck("id")).to include(prompt.id)
    end

    it "keeps the tracked profile without a campaign" do
      delete_campaign

      expect(profile.reload).to have_attributes(campaign_id: nil, active: true)
    end

    it "leaves prompts and profiles of other campaigns alone" do
      other = create(:campaign, workspace: workspace, creator: owner)
      prompt.update!(campaign: other)
      profile.update!(campaign: other)

      delete_campaign

      expect(prompt.reload.campaign_id).to eq(other.id)
      expect(profile.reload.campaign_id).to eq(other.id)
    end
  end

  describe "DELETE /v1/workspaces/:id" do
    it "deletes a workspace whose campaign has a compose prompt and a tracked profile" do
      delete "/v1/workspaces/#{workspace.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(Workspace.exists?(workspace.id)).to be(false)
      expect(ComposePrompt.exists?(prompt.id)).to be(false)
      expect(TrackedProfile.exists?(profile.id)).to be(false)
    end
  end
end
