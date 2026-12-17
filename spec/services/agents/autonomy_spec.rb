# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Autonomy do
  let(:workspace) { create(:workspace) }

  it "defaults to scheduling for approval and never publishes without review" do
    expect(described_class.level(workspace)).to eq("approve")
    expect(described_class.may_schedule?(workspace)).to be(true)
    expect(described_class.may_publish_without_review?(workspace)).to be(false)
  end

  it "keeps a workspace that chose drafts only to drafts, and ignores unknown levels" do
    workspace.update!(settings: { "agents" => { "autonomy" => "draft_only" } })
    expect(described_class.may_schedule?(workspace)).to be(false)

    workspace.update!(settings: { "agents" => { "autonomy" => "publish" } })
    expect(described_class.level(workspace)).to eq("approve")
  end
end
