# frozen_string_literal: true

require "rails_helper"

# The billing page's usage limits are those of the plan the workspace is on now.
# The usage quota written when a workspace is created holds the Free limits and
# nothing rewrites it when the plan changes.
RSpec.describe "Billing usage limits", type: :request do
  let(:user) { create(:user) }
  let!(:free) { create_plan("free", 0, "members" => 3, "drafts" => 50, "ai_generations" => 50) }
  let!(:team) do
    create_plan("team", 9900, "members" => 10, "drafts" => 500, "ai_generations" => 2000, "integrations" => 5)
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
    expect(limits_in(usage)).to eq("members_limit" => 3, "drafts_limit" => 50,
                                   "ai_requests_limit" => 50, "integrations_limit" => nil)
  end

  it "shows the new plan's limits after the plan changes" do
    workspace.workspace_subscription.update!(subscription_plan: team)

    expect(limits_in(usage)).to eq("members_limit" => 10, "drafts_limit" => 500,
                                   "ai_requests_limit" => 2000, "integrations_limit" => 5)
  end

  it "returns to the Free limits after a downgrade" do
    workspace.workspace_subscription.update!(subscription_plan: team)
    workspace.workspace_subscription.update!(subscription_plan: free)

    expect(usage["members_limit"]).to eq(3)
  end

  it "shows the seats set by hand as the member limit of a manual override" do
    workspace.workspace_subscription.update!(subscription_plan: team, manual_override: true, user_count: 4)

    expect(usage["members_limit"]).to eq(4)
  end

  it "keeps the plan's member limit for a manual override with no seat count" do
    workspace.workspace_subscription.update!(subscription_plan: team, manual_override: true, user_count: 0)

    expect(usage["members_limit"]).to eq(10)
  end

  it "shows limits for a workspace that has no usage quota row" do
    workspace.usage_quota.destroy!

    expect(usage["members_limit"]).to eq(3)
  end

  it "falls back to the usage quota for a workspace without a subscription" do
    workspace.workspace_subscription.destroy!

    expect(usage["members_limit"]).to eq(3)
  end

  it "returns no usage for a workspace with neither a subscription nor a quota" do
    workspace.workspace_subscription.destroy!
    workspace.usage_quota.destroy!

    expect(usage).to eq({})
  end
end
