# frozen_string_literal: true

require "rails_helper"

RSpec.describe CampaignSerializer do
  subject(:serialized) do
    CampaignSerializer.new(campaign).serializable_hash
                      .dig(:data, :attributes, :messaging_snippets)
  end

  let(:workspace) { create(:workspace) }
  let(:user)      { create(:user) }

  let(:campaign) do
    create(:campaign,
           workspace: workspace,
           created_by_id: user.id,
           messaging_snippets: [
             { "text" => "Hey {{firstName}}, I noticed you work at {{company}}." },
             { "text" => "No variables here." },
             { "text" => "Repeated: {{name}} and {{name}} again." }
           ])
  end

  it "includes variables extracted from each snippet" do
    expect(serialized[0]).to eq(
      "text" => "Hey {{firstName}}, I noticed you work at {{company}}.",
      "variables" => %w[firstName company]
    )
  end

  it "returns an empty variables array when snippet has no {{ }} tokens" do
    expect(serialized[1]).to eq(
      "text" => "No variables here.",
      "variables" => []
    )
  end

  it "deduplicates repeated variable names" do
    expect(serialized[2]).to eq(
      "text" => "Repeated: {{name}} and {{name}} again.",
      "variables" => ["name"]
    )
  end

  it "returns an empty array when messaging_snippets is nil" do
    campaign_nil = create(:campaign, workspace: workspace, created_by_id: user.id, messaging_snippets: nil)
    result = CampaignSerializer.new(campaign_nil).serializable_hash.dig(:data, :attributes, :messaging_snippets)
    expect(result).to eq([])
  end
end
