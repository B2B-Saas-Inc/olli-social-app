# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Short link clicks", :short_links do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/short_links" }
  let(:link) { create(:short_link, workspace: workspace) }

  def click!(bot: false, at: 1.hour.ago)
    ShortLinkClick.create!(short_link: link, workspace: workspace, clicked_at: at, network: "linkedin",
                           device: "desktop", bot: bot)
  end

  %w[free team].each do |plan|
    it "shows a member the clicks on the #{plan} plan, bots apart" do
      put_on_plan(workspace, plan) unless plan == "free"
      2.times { click! }
      click!(bot: true)

      get path, headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data).to include("total_clicks" => 2, "bot_clicks" => 1, "by_device" => { "desktop" => 2 })
      expect(data["links"].sole).to include("id" => link.id, "clicks" => 2, "bot_clicks" => 1, "network" => "linkedin")
    end
  end

  it "counts only clicks after since" do
    click!(at: 3.days.ago)
    click!

    get path, params: { since: 1.day.ago.iso8601 }, headers: auth_headers_for(member)

    expect(response.parsed_body.dig("data", "total_clicks")).to eq(1)
  end

  it "refuses a since it cannot read" do
    get path, params: { since: "last week" }, headers: auth_headers_for(member)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.dig("error", "code")).to eq("INVALID_SINCE")
  end

  it "shows nothing to someone outside the workspace" do
    get path, headers: auth_headers_for(create(:user))

    expect(response.status).to be_in([403, 404])
  end
end
