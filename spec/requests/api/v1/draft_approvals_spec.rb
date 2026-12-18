# frozen_string_literal: true

require "rails_helper"

# Approvals for drafts the agents wrote: the author approves (which schedules
# the post on their account) or turns it down; an admin may only turn down
# someone else's.
RSpec.describe "Draft approvals" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:author) { member_of(workspace) }
  let(:teammate) { member_of(workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let!(:account) { create(:social_account, workspace: workspace, user: author, platform_name: "linkedin") }
  let(:writer_run) do
    AgentRun.create!(workspace: workspace, user: author, agent: "platform_writer", trigger: "agent", status: "succeeded",
                     trace_id: "t", span_id: "s", output: { "candidates" => [{ "text" => "Draft text" }] })
  end
  let(:draft) do
    create(:draft, workspace: workspace, user: author, platform: "linkedin", content: "Draft text",
                   agent_run: writer_run, approval_state: "waiting")
  end
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let(:json) { response.parsed_body }

  it "lets the author approve it at a time they pick, which schedules it", :aggregate_failures do
    at = 2.days.from_now.change(usec: 0)
    post "#{base}/drafts/#{draft.id}/approve", params: { at: at.iso8601 }, headers: auth_headers_for(author)

    expect(response).to have_http_status(:created)
    event = CalendarEvent.find(json.dig("data", "calendar_event_ids").sole)
    expect(event).to have_attributes(social_account_id: account.id, scheduled_for: at, draft_id: draft.id)
    expect(draft.reload.approval_state).to eq("approved")
  end

  it "doesn't let anyone else approve it, admins included", :aggregate_failures do
    [teammate, admin].each do |someone|
      post "#{base}/drafts/#{draft.id}/approve", params: { at: 2.days.from_now.iso8601 }, headers: auth_headers_for(someone)
      expect(response).to have_http_status(:forbidden)
      post "#{base}/drafts/#{draft.id}/schedule", params: { social_account_id: account.id, scheduled_for: 2.days.from_now.iso8601 },
                                                  headers: auth_headers_for(someone)
      expect(response).to have_http_status(:forbidden)
    end
    expect(CalendarEvent.where(draft_id: draft.id)).to be_empty
  end

  it "says why it can't schedule", :aggregate_failures do
    account.destroy!
    post "#{base}/drafts/#{draft.id}/approve", params: { at: 2.days.from_now.iso8601 }, headers: auth_headers_for(author)
    expect(response).to have_http_status(:unprocessable_content)
    expect(json.dig("error", "message")).to include("Connect your LinkedIn account")
  end

  it "approves it when the author schedules it from Compose" do
    post "#{base}/drafts/#{draft.id}/schedule", params: { social_account_id: account.id, scheduled_for: 2.days.from_now.iso8601 },
                                                headers: auth_headers_for(author)
    expect([response.status, draft.reload.approval_state]).to eq([201, "approved"])
  end

  describe "turning down" do
    it "lets the author or an admin turn it down with a note, but no one else", :aggregate_failures do
      post "#{base}/drafts/#{draft.id}/reject", params: { note: "Too salesy." }, headers: auth_headers_for(teammate)
      expect(response).to have_http_status(:forbidden)

      post "#{base}/drafts/#{draft.id}/reject", params: { note: "Too salesy." }, headers: auth_headers_for(admin)
      expect(response).to have_http_status(:ok)
      expect(json.dig("data", "attributes")).to include("approval_state" => "rejected", "approval_note" => "Too salesy.",
                                                        "approved_by_id" => admin.id)
    end

    it "refuses a long note and a draft that isn't waiting", :aggregate_failures do
      post "#{base}/drafts/#{draft.id}/reject", params: { note: "x" * 1001 }, headers: auth_headers_for(author)
      expect(json.dig("error", "code")).to eq("INVALID_NOTE")

      draft.update!(approval_state: "approved")
      post "#{base}/drafts/#{draft.id}/reject", headers: auth_headers_for(author)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "lets an admin turn down a held automation's draft, which ends its run as a draft", :aggregate_failures do
      automation = workspace.automations.new(name: "Held", created_by: admin, trigger_type: "webhook")
      automation.save!(validate: false)
      run = AutomationRun.create!(automation: automation, workspace: workspace, status: "held")
      held = create(:draft, workspace: workspace, user: admin, automation_run: run, approval_state: "waiting")

      post "#{base}/drafts/#{held.id}/reject", headers: auth_headers_for(author)
      expect(response).to have_http_status(:forbidden)
      post "#{base}/drafts/#{held.id}/reject", headers: auth_headers_for(admin)
      expect([held.reload.approval_state, run.reload.status]).to eq(%w[rejected drafted])
    end
  end

  describe "the Approvals list" do
    let!(:theirs) do
      create(:draft, workspace: workspace, user: teammate, platform: "linkedin", agent_run: writer_run, approval_state: "waiting")
    end

    before do
      draft
      create(:draft, workspace: workspace, user: author, approval_state: "none")
    end

    it "shows each person their own waiting agent drafts, with the author", :aggregate_failures do
      get "#{base}/drafts", params: { approval: "waiting" }, headers: auth_headers_for(author)
      expect(json["data"].pluck("id")).to eq([draft.id])
      expect(json["included"].pluck("id")).to include(author.id)
    end

    it "shows an admin every waiting draft" do
      get "#{base}/drafts", params: { approval: "waiting" }, headers: auth_headers_for(admin)
      expect(json["data"].pluck("id")).to contain_exactly(draft.id, theirs.id)
    end

    it "counts them in the sidebar", :aggregate_failures do
      get "#{base}/me/nav_counts", headers: auth_headers_for(author)
      expect(response.parsed_body.dig("data", "attributes", "approvals_waiting")).to eq(1)
      get "#{base}/me/nav_counts", headers: auth_headers_for(admin)
      expect(response.parsed_body.dig("data", "attributes", "approvals_waiting")).to eq(2)
    end
  end
end
