# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Draft suggestions" do
  include ActiveJob::TestHelper

  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:draft) { create(:draft, workspace: workspace, user: member) }

  def ask(as: member, id: draft.id)
    post "/v1/workspaces/#{workspace.slug}/drafts/#{id}/suggest_time", headers: auth_headers_for(as)
  end

  it "asks the scheduling agent for a time", :aggregate_failures do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    expect { ask }.to have_enqueued_job(Agents::SchedulerJob).with(workspace.id, [draft.id], member.id)
    expect(response).to have_http_status(:accepted)
  end

  it "says when agents are off", :aggregate_failures do
    allow(FeatureFlagService).to receive(:enabled?).and_return(false)
    expect { ask }.not_to have_enqueued_job(Agents::SchedulerJob)
    expect(response.parsed_body.dig("error", "code")).to eq("AGENTS_UNAVAILABLE")
  end

  it "needs the draft's network" do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    ask(id: create(:draft, workspace: workspace, user: member, platform: nil).id)
    expect(response.parsed_body.dig("error", "code")).to eq("NO_NETWORK")
  end
end
