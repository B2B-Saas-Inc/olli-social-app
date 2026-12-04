# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Team deletion", type: :request do
  let(:admin) { create(:user) }
  let(:workspace) { create(:workspace, owner: admin) }
  let!(:team) { Team.create!(workspace: workspace, creator: admin, name: "Sales") }

  def delete_team(as: admin)
    delete "/v1/workspaces/#{workspace.id}/teams/#{team.id}", headers: auth_headers_for(as)
  end

  describe "DELETE /v1/workspaces/:workspace_id/teams/:id" do
    it "deletes a team with no campaigns" do
      expect { delete_team }.to change(Team, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(Team.exists?(team.id)).to be(false)
    end

    it "removes the team's memberships and keeps the people in the workspace" do
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace)
      TeamMembership.create!(team: team, user: member)

      expect { delete_team }.to change(TeamMembership, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(workspace.members).to include(member)
    end

    it "unlinks the team's campaigns and keeps them, with their other teams" do
      other_team = Team.create!(workspace: workspace, creator: admin, name: "Marketing")
      shared = create(:campaign, workspace: workspace, creator: admin, teams: [team, other_team])
      solo = create(:campaign, workspace: workspace, creator: admin, teams: [team])

      expect { delete_team }.to change(CampaignTeam, :count).by(-2)

      expect(response).to have_http_status(:ok)
      expect(Campaign.where(id: [shared.id, solo.id]).count).to eq(2)
      expect(shared.reload.teams).to contain_exactly(other_team)
      expect(solo.reload.teams).to be_empty
    end

    it "refuses a member who is not an admin" do
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace)

      expect { delete_team(as: member) }.not_to change(Team, :count)

      expect(response).to have_http_status(:forbidden)
    end
  end
end
