# frozen_string_literal: true

require "rails_helper"

RSpec.describe "GET /v1/workspaces/:workspace_id/integrations/slack/channels", type: :request do
  let(:workspace) { create(:workspace) }

  before do
    create(:integration, workspace: workspace, user: workspace.owner, platform: "slack", access_token: "xoxb-bot")
  end

  def stub_channel_list(*names, next_cursor: "")
    channels = names.map { |name| { id: "C#{name}", name: name } }
    stub_request(:get, %r{slack\.com/api/conversations\.list})
      .to_return(body: { ok: true, channels: channels, response_metadata: { next_cursor: next_cursor } }.to_json)
  end

  def list_channels
    get "/v1/workspaces/#{workspace.slug}/integrations/slack/channels", headers: auth_headers_for(workspace.owner)
  end

  it "counts the channels it returns" do
    stub_channel_list("general", "random", "launches", next_cursor: "page2")

    list_channels

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig("data", "channels").pluck("name")).to eq(%w[general random launches])
    expect(response.parsed_body.dig("data", "next_cursor")).to eq("page2")
    expect(response.parsed_body.dig("meta", "count")).to eq(3)
  end

  it "counts none when the workspace has no channels" do
    stub_channel_list

    list_channels

    expect(response.parsed_body.dig("meta", "count")).to eq(0)
  end
end
