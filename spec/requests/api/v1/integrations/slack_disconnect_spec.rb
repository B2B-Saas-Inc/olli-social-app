# frozen_string_literal: true

require "rails_helper"

# Slack serves the whole workspace, so a member may disconnect only the
# connection they made. A teammate's takes a workspace admin.
RSpec.describe "DELETE /v1/workspaces/:workspace_id/integrations/slack/disconnect", type: :request do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }

  def connect(holder, **attributes)
    create(:integration, workspace: workspace, user: holder, platform: "slack", **attributes)
  end

  def disconnect(headers)
    delete "/v1/workspaces/#{workspace.slug}/integrations/slack/disconnect", headers: headers
  end

  def api_key_headers(user)
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
      p.assign_attributes(name: "Team", price_per_user_cents: 2900, active: true, features: [], limits: {})
    end
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900)
    { "X-API-Key" => ApiKey.generate_for(user, name: "MCP").fetch(:token) }
  end

  %i[member influencer vip].each do |role|
    it "keeps a teammate's connection when asked by role: #{role}" do
      slack = connect(workspace.owner)

      disconnect(auth_headers_for(member_of(workspace, role: role)))

      expect(response).to have_http_status(:not_found)
      expect(slack.reload).to be_status_active
    end
  end

  it "keeps a teammate's connection when a member's API key asks" do
    slack = connect(workspace.owner)

    disconnect(api_key_headers(member))

    expect(response).to have_http_status(:not_found)
    expect(slack.reload).to be_status_active
  end

  it "lets a member disconnect their own and leaves an older one alone" do
    older = connect(workspace.owner, connected_at: 2.days.ago)
    own = connect(member, connected_at: 1.day.ago)

    disconnect(auth_headers_for(member))

    expect(response).to have_http_status(:ok)
    expect(own.reload).to be_status_inactive
    expect(older.reload).to be_status_active
  end

  it "lets a workspace admin disconnect a teammate's" do
    slack = connect(member)

    disconnect(auth_headers_for(workspace.owner))

    expect(response).to have_http_status(:ok)
    expect(slack.reload).to be_status_inactive
  end

  it "still lets a member list channels through a teammate's connection" do
    connect(workspace.owner)
    allow(Slack::ChannelService).to receive(:new)
      .and_return(instance_double(Slack::ChannelService, list_channels: { channels: [], next_cursor: nil }))

    get "/v1/workspaces/#{workspace.slug}/integrations/slack/channels", headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
  end
end
