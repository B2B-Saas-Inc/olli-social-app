# frozen_string_literal: true

require "rails_helper"

# Truncation: RubyPi runs each tool in a thread with its own database connection.
RSpec.describe Agents::Scheduler, :truncation do
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace, time_zone: "America/Chicago") }
  let(:draft) { create(:draft, workspace: workspace, user: workspace.owner, content: "We shipped the new report.") }
  let(:monday_eight) { "2026-12-21T14:00:00Z" }
  let(:christmas) { "2026-12-25T14:00:00Z" }

  before do
    travel_to Time.utc(2026, 12, 21, 8)
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_ai_request_quota!: true))
    allow(Ai::Jev).to receive(:enabled?).and_return(false)
  end

  def schedule(*responses)
    allow(RubyPi::LLM).to receive(:model).and_return(FakeAgentProvider.new(*responses),
                                                     FakeAgentProvider.new(provider: :gemini))
    described_class.run(workspace: workspace, input: { "draft_ids" => [draft.id] }, trigger: "user")
  end

  def look = FakeAgentProvider.tool_call(:candidate_times, { "draft_id" => draft.id })

  def suggest(at, reason = "The soonest weekday morning.")
    FakeAgentProvider.tool_call(:suggest_time, { "draft_id" => draft.id, "at" => at, "reason" => reason })
  end

  it "saves a suggested time on the draft and schedules nothing", :aggregate_failures do
    run = nil
    expect { run = schedule(look, suggest(monday_eight), FakeAgentProvider.text("Monday at 8.")) }
      .not_to change(CalendarEvent, :count)

    expect(draft.reload.schedule_suggestion).to eq("at" => monday_eight, "reason" => "The soonest weekday morning.",
                                                   "agent_run_id" => run.id)
    expect(run).to have_attributes(status: "succeeded")
    expect(run.output).to include("skipped" => [], "suggested" => [hash_including("draft_id" => draft.id,
                                                                                  "local" => "Mon Dec 21, 8:00 AM")])
  end

  it "refuses a time it was not offered" do
    schedule(suggest(monday_eight), look, suggest("2026-12-21T14:05:00Z"), FakeAgentProvider.text("None."))
    expect(draft.reload.schedule_suggestion).to eq({})
  end

  it "refuses a holiday unless the post is about it", :aggregate_failures do
    schedule(look, suggest(christmas), FakeAgentProvider.text("None."))
    expect(draft.reload.schedule_suggestion).to eq({})

    draft.update!(content: "Merry Christmas Day from all of us.")
    schedule(look, suggest(christmas, "It is Christmas Day, which the post is about."), FakeAgentProvider.text("Friday."))
    expect(draft.reload.schedule_suggestion).to include("at" => christmas, "holiday" => "Christmas Day")
  end

  it "refuses a reason Jev finds the candidate does not support", :aggregate_failures do
    allow(Ai::Jev).to receive(:enabled?).and_return(true)
    jev = FakeJev.new(noul: { "supported" => 0.2 })
    allow(Ai::Jev::Client).to receive(:new).and_return(jev)

    schedule(look, suggest(monday_eight, "Mondays get twice the clicks."), FakeAgentProvider.text("Tried."))

    expect(draft.reload.schedule_suggestion).to eq({})
    expect(jev.requests.sole[:state][:candidate]).to include("at" => monday_eight, "weekday" => "monday")
  end

  it "only times drafts that name a network" do
    expect(described_class.timeable(workspace, [create(:draft, workspace: workspace, platform: nil).id])).to be_empty
  end
end
