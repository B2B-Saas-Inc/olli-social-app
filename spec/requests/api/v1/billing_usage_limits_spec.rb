# frozen_string_literal: true

require "rails_helper"

# The billing page's usage limits are those of the plan the workspace is on now,
# not of the usage quota written when the workspace was created.
RSpec.describe "Billing usage limits", type: :request do
  let(:user) { create(:user) }
  let!(:free) { create_plan("free", 0, "members" => 1, "drafts" => 50, "ai_generations" => 100) }
  let!(:team) do
    create_plan("team", 9900, "members" => 3, "drafts" => 500, "ai_generations" => 5000, "integrations" => 5)
  end
  let(:workspace) do
    WorkspaceService.new(user).create_workspace(name: "Acme", slug: "acme").fetch(:workspace)
  end

  def create_plan(slug, price_cents, limits)
    SubscriptionPlan.create!(name: slug.titleize, slug: slug, price_per_user_cents: price_cents,
                             active: true, features: [], limits: limits)
  end

  def usage
    get "/v1/workspaces/#{workspace.id}/billing", headers: auth_headers_for(user)
    expect(response).to have_http_status(:ok)
    response.parsed_body.dig("data", "usage")
  end

  def limits_in(usage)
    usage.slice("members_limit", "drafts_limit", "ai_requests_limit", "integrations_limit")
  end

  it "shows the Free limits for a new workspace" do
    expect(limits_in(usage)).to eq("members_limit" => 1, "drafts_limit" => 50,
                                   "ai_requests_limit" => 100, "integrations_limit" => nil)
  end

  it "shows the new plan's limits after the plan changes" do
    workspace.workspace_subscription.update!(subscription_plan: team)

    expect(limits_in(usage)).to eq("members_limit" => 3, "drafts_limit" => 500,
                                   "ai_requests_limit" => 5000, "integrations_limit" => 5)
  end

  it "returns to the Free limits after a downgrade" do
    workspace.workspace_subscription.update!(subscription_plan: team)
    workspace.workspace_subscription.update!(subscription_plan: free)

    expect(usage["members_limit"]).to eq(1)
  end

  it "shows the seats set by hand as the member limit of a manual override" do
    workspace.workspace_subscription.update!(subscription_plan: team, manual_override: true, user_count: 4)

    expect(usage["members_limit"]).to eq(4)
  end

  it "keeps the plan's member limit for a manual override with no seat count" do
    workspace.workspace_subscription.update!(subscription_plan: team, manual_override: true, user_count: 0)

    expect(usage["members_limit"]).to eq(3)
  end

  it "shows the extra seats Stripe bills as part of the member limit" do
    workspace.workspace_subscription.update!(subscription_plan: team, stripe_subscription_id: "sub_1",
                                             user_count: 12)

    expect(usage["members_limit"]).to eq(12)
  end

  it "shows no limit where the plan is unlimited" do
    team.update!(limits: { "members" => -1, "ai_generations" => -1 })
    workspace.workspace_subscription.update!(subscription_plan: team)

    expect(usage.values_at("members_limit", "ai_requests_limit")).to eq([nil, nil])
  end

  it "shows the Free limits for a workspace without a subscription" do
    workspace.workspace_subscription.destroy!

    expect(usage["members_limit"]).to eq(1)
  end
end
