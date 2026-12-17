# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Context entries" do
  include ActiveJob::TestHelper

  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/context_entries" }
  let(:run) do
    AgentRun.create!(workspace: workspace, agent: "context_steward", trigger: "schedule", trace_id: "t", span_id: "s")
  end

  before { allow(Ai::Jev).to receive(:enabled?).and_return(false) }

  def add(as:, **entry)
    post base, params: { context_entry: { kind: "rule", body: "No emojis." }.merge(entry) },
               headers: auth_headers_for(as), as: :json
  end

  def attributes = response.parsed_body.dig("data", "attributes")

  it "is closed where agents are off" do
    allow(FeatureFlagService).to receive(:evaluate).and_return({})
    get base, headers: auth_headers_for(admin)
    expect(response).to have_http_status(:not_found)
  end

  it "lets an admin add a note about the workspace", :aggregate_failures do
    add(as: admin, title: "Emojis")
    expect(response).to have_http_status(:created)
    expect(attributes).to include("kind" => "rule", "status" => "active", "title" => "Emojis", "editable" => true)
  end

  it "lets a member add a note only about themselves", :aggregate_failures do
    add(as: member)
    expect(response).to have_http_status(:forbidden)

    add(as: member, kind: "voice", body: "I write short.", author_id: member.id)
    expect(response).to have_http_status(:created)
    expect(workspace.context_entries.sole).to have_attributes(author: member, source_ref: "voice_card")
  end

  it "lists live notes, and proposals with their count", :aggregate_failures do
    ContextStore.add(workspace: workspace, kind: "fact", body: "We serve 400 teams.", by: run, source_type: "agent")
    ContextStore.add(workspace: workspace, kind: "rule", body: "No emojis.", by: admin, source_type: "user")

    get base, headers: auth_headers_for(member)
    expect(response.parsed_body["data"].map { |row| row.dig("attributes", "body") }).to eq(["No emojis."])
    expect(response.parsed_body.dig("meta", "proposed_count")).to eq(1)

    get base, params: { status: "proposed" }, headers: auth_headers_for(admin)
    expect(response.parsed_body["data"].map { |row| row.dig("attributes", "body") }).to eq(["We serve 400 teams."])
  end

  it "lets only an admin approve a proposal", :aggregate_failures do
    proposal = ContextStore.add(workspace: workspace, kind: "fact", body: "400 teams.", by: run, source_type: "agent")

    post "#{base}/#{proposal.id}/approve", headers: auth_headers_for(member)
    expect(response).to have_http_status(:forbidden)

    post "#{base}/#{proposal.id}/approve", headers: auth_headers_for(admin)
    expect(attributes).to include("status" => "active")
  end

  it "changes a note by adding a new version, with the history kept", :aggregate_failures do
    entry = ContextStore.add(workspace: workspace, kind: "fact", body: "400 teams.", by: admin, source_type: "user")

    patch "#{base}/#{entry.id}", params: { context_entry: { body: "450 teams." } }, headers: auth_headers_for(admin),
                                 as: :json
    revised_id = response.parsed_body.dig("data", "id")
    get "#{base}/#{revised_id}/history", headers: auth_headers_for(admin)

    versions = response.parsed_body.dig("data", "versions").map { |row| row.dig("attributes", "body") }
    expect(versions).to eq(["450 teams.", "400 teams."])
    expect(response.parsed_body.dig("data", "events").pluck("action")).to include("added", "superseded")
  end

  it "refuses to remove a note that comes from settings" do
    entry = ContextStore.add(workspace: workspace, kind: "rule", body: "Be plain.", by: :system,
                             source_type: "setting", source_ref: "settings.ai_instructions")
    delete "#{base}/#{entry.id}", headers: auth_headers_for(admin)
    expect(response.parsed_body.dig("error", "code")).to eq("CONTEXT_REFUSED")
  end

  describe "refresh_insights" do
    before { allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" } }

    it "asks the analytics agent to update the insights" do
      published_with_numbers(workspace, count: 10)
      expect { post "#{base}/refresh_insights", headers: auth_headers_for(admin) }
        .to have_enqueued_job(Agents::AnalyticsJob).with(workspace.id, admin.id)
      expect(response).to have_http_status(:accepted)
    end

    it "says when there are too few posts with numbers", :aggregate_failures do
      post "#{base}/refresh_insights", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("NOT_ENOUGH_POSTS")
    end

    it "is for admins" do
      post "#{base}/refresh_insights", headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)
    end
  end

  it "asks the steward to rewrite the caller's voice card" do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    expect { post "#{base}/refresh_voice", headers: auth_headers_for(member) }
      .to have_enqueued_job(Agents::ContextStewardJob).with(workspace.id, [member.id], member.id)
  end
end
