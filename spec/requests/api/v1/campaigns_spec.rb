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
