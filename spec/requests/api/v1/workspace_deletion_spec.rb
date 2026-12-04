# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Workspace deletion", type: :request do
  let(:owner) { create(:user) }
  let!(:workspace) { create(:workspace, owner: owner) }

  def delete_workspace
    delete "/v1/workspaces/#{workspace.id}", headers: auth_headers_for(owner)
  end

  def create_team(in_workspace = workspace)
    Team.create!(workspace: in_workspace, creator: in_workspace.owner, name: "Sales")
  end

  describe "DELETE /v1/workspaces/:id" do
    it "deletes a workspace that has a team" do
      team = create_team
      TeamMembership.create!(team: team, user: owner)

      expect { delete_workspace }.to change(Workspace, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(Team.exists?(team.id)).to be(false)
      expect(TeamMembership.where(team_id: team.id)).to be_empty
      expect(User.exists?(owner.id)).to be(true)
    end

    it "deletes a workspace whose team is on a campaign" do
      campaign = create(:campaign, workspace: workspace, creator: owner, teams: [create_team])

      delete_workspace

      expect(response).to have_http_status(:ok)
      expect(Campaign.exists?(campaign.id)).to be(false)
      expect(CampaignTeam.where(campaign_id: campaign.id)).to be_empty
    end

    it "deletes the workspace's feature flag overrides and leaves other workspaces' alone" do
      FeatureFlagOverride.create!(workspace: workspace, flag_name: "beta", enabled: true)
      kept = FeatureFlagOverride.create!(workspace: create(:workspace), flag_name: "beta", enabled: true)

      expect { delete_workspace }.to change(FeatureFlagOverride, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(FeatureFlagOverride.exists?(kept.id)).to be(true)
    end

    it "deletes the workspace's notification preferences and leaves other workspaces' alone" do
      NotificationPreference.for(owner, workspace)
      kept = NotificationPreference.for(owner, create(:workspace))

      expect { delete_workspace }.to change(NotificationPreference, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(NotificationPreference.exists?(kept.id)).to be(true)
    end
  end

  describe "DELETE /v1/admin/workspaces/:id" do
    it "lets a superadmin delete a workspace that has a team" do
      team = create_team
      superadmin = create(:user, superadmin: true)

      delete "/v1/admin/workspaces/#{workspace.id}", headers: auth_headers_for(superadmin)

      expect(response).to have_http_status(:ok)
      expect(Workspace.exists?(workspace.id)).to be(false)
      expect(Team.exists?(team.id)).to be(false)
    end
  end
end
