# frozen_string_literal: true

require "rails_helper"

# The Avatar reads the workspace's time zone with get_workspace and sees it in
# its context, so it can talk about times as the workspace does (spec 13.3).
RSpec.describe Ai::AvatarToolRegistry, "#workspace_tools" do
  let(:workspace) { create(:workspace, time_zone: "America/New_York") }
  let(:member) { member_of(workspace) }

  it "is in the published tool schema" do
    names = described_class.schema_definitions.map { |tool| tool.dig(:function, :name).to_s }

    expect(names).to include("get_workspace")
  end

  it "returns the time zone to any member" do
    result = described_class.registry_for(user: member, workspace: workspace).find("get_workspace").call({})

    expect(result[:time_zone]).to eq("America/New_York")
    expect(result[:name]).to eq(workspace.name)
  end

  it "puts the time zone in the Avatar's context" do
    allow(FeatureFlagService).to receive(:evaluate).and_return({})
    context = Ai::WorkspaceContextEnricher.new(user: member, workspace: workspace).build_context

    expect(context).to include("Time Zone: America/New_York")
  end
end
