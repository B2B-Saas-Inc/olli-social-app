# frozen_string_literal: true

require "rails_helper"

# The people on a campaign are the members of its teams. A campaign's member
# count covers them, and they are told once the campaign is live.
RSpec.describe "Api::V1::Campaigns teams", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner)     { workspace.owner }
  let(:headers)   { auth_headers_for(owner) }

  let(:ana)  { create(:user) }
  let(:ben)  { create(:user) }
  let(:gone) { create(:user) }

  let(:sales) { Team.create!(workspace: workspace, creator: owner, name: "Sales") }
  let(:brand) { Team.create!(workspace: workspace, creator: owner, name: "Brand") }

  before do
    create(:workspace_membership, workspace: workspace, user: ana)
    create(:workspace_membership, workspace: workspace, user: ben)
    create(:workspace_membership, :inactive, workspace: workspace, user: gone)
    [owner, ana, gone].each { |user| TeamMembership.create!(team: sales, user: user) }
    [ana, ben].each { |user| TeamMembership.create!(team: brand, user: user) }
  end

  def update_campaign(campaign, attributes)
    patch "/v1/workspaces/#{workspace.slug}/campaigns/#{campaign.id}",
          params: { campaign: attributes }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
  end

  def told_ids
    Notification.where(notification_type: "campaign_assigned").pluck(:user_id)
  end

  describe "telling people they are on a campaign" do
    it "tells the active members of a team added to a live campaign, but not the editor" do
      campaign = create(:campaign, workspace: workspace, creator: owner, status: :active)

      update_campaign(campaign, team_ids: [sales.id])

      expect(told_ids).to eq([ana.id])
    end

    it "tells nobody about a draft, then everyone on it when it goes live" do
      campaign = create(:campaign, workspace: workspace, creator: owner, status: :draft)

      update_campaign(campaign, team_ids: [sales.id, brand.id])
      expect(told_ids).to be_empty

      update_campaign(campaign, status: "active")
      expect(told_ids).to contain_exactly(ana.id, ben.id)
    end

    it "tells each person once, and not again on a later save" do
      campaign = create(:campaign, workspace: workspace, creator: owner, status: :active)

      update_campaign(campaign, team_ids: [sales.id, brand.id])
      update_campaign(campaign, title: "Renamed", team_ids: [sales.id, brand.id])

      expect(told_ids).to contain_exactly(ana.id, ben.id)
    end

    it "tells only the people a newly added team brings" do
      campaign = create(:campaign, workspace: workspace, creator: owner, status: :active)
      update_campaign(campaign, team_ids: [sales.id])

      update_campaign(campaign, team_ids: [sales.id, brand.id])

      expect(told_ids).to contain_exactly(ana.id, ben.id)
    end

    it "tells the members of the teams of a campaign created live" do
      put_on_plan(workspace, "team")

      post "/v1/workspaces/#{workspace.slug}/campaigns",
           params: { campaign: { title: "Launch", purpose: "awareness", status: "active", team_ids: [brand.id] } },
           headers: headers, as: :json

      expect(response).to have_http_status(:created)
      expect(told_ids).to contain_exactly(ana.id, ben.id)
    end
  end

  describe "the member count" do
    it "counts each active member of its teams, and anyone assigned directly, once" do
      campaign = create(:campaign, workspace: workspace, creator: owner, status: :draft)
      campaign.campaign_teams.create!(team: sales)
      campaign.campaign_teams.create!(team: brand)
      campaign.campaign_assignments.create!(user: ben)

      get "/v1/workspaces/#{workspace.slug}/campaigns/#{campaign.id}", headers: headers

      # owner and ana through Sales, ana and ben through Brand, ben directly; gone is inactive.
      expect(response.parsed_body.dig("data", "attributes", "assigned_user_count")).to eq(3)
    end

    it "ignores a team of another workspace linked before links were checked" do
      campaign = create(:campaign, workspace: workspace, creator: owner)
      elsewhere = create(:workspace)
      stray = Team.create!(workspace: elsewhere, creator: elsewhere.owner, name: "Stray")
      TeamMembership.create!(team: stray, user: ana)
      CampaignTeam.insert({ campaign_id: campaign.id, team_id: stray.id })

      expect(campaign.member_ids).to be_empty
    end
  end
end
