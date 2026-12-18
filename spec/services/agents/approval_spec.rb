# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Approval do
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace, time_zone: "America/Chicago") }
  let(:author) { member_of(workspace) }
  let!(:account) { create(:social_account, workspace: workspace, user: author, platform_name: "linkedin") }
  let(:writer_run) do
    AgentRun.create!(workspace: workspace, user: author, agent: "platform_writer", trigger: "agent", status: "succeeded",
                     trace_id: "trace-1", span_id: "span-1",
                     output: { "candidates" => [{ "text" => "We shipped the new calendar today.", "rank" => 1 }] })
  end
  let(:draft) do
    create(:draft, workspace: workspace, user: author, platform: "linkedin", content: "We shipped the new calendar today.",
                   agent_run: writer_run, approval_state: "waiting")
  end
  # Monday 21 December 2026, 2 AM in Chicago.
  let(:now) { Time.utc(2026, 12, 21, 8) }

  around { |example| travel_to(now) { example.run } }

  before do
    workspace.posting_windows.create!(name: "Mornings", start_minute: 540, end_minute: 720, days: [0, 1, 2, 3, 4],
                                      platforms: ["linkedin"], timing_mode: "fixed_times", fixed_times: [570, 660])
  end

  def approval = described_class.new(draft, user: author)

  it "schedules the draft at the suggested time on the author's account", :aggregate_failures do
    draft.update!(schedule_suggestion: { "at" => "2026-12-22T17:00:00Z", "reason" => "Tuesday middays do well." })
    events = approval.approve!

    event = events.sole
    expect(event).to have_attributes(social_account_id: account.id, draft_id: draft.id, status: "scheduled",
                                     scheduled_for: Time.utc(2026, 12, 22, 17))
    expect(draft.reload).to have_attributes(approval_state: "approved", approved_by: author,
                                            scheduled_for: Time.utc(2026, 12, 22, 17))
    expect(draft.approval_decided_at).to be_present
  end

  it "takes the next open slot when the suggested time was taken since, and says so", :aggregate_failures do
    draft.update!(schedule_suggestion: { "at" => "2026-12-22T17:00:00Z", "reason" => "Midday." })
    create(:calendar_event, workspace: workspace, user: author, social_account: account, status: :scheduled,
                            content: "Already booked.", scheduled_for: Time.utc(2026, 12, 22, 17, 10))
    service = approval
    event = service.approve!.sole

    expect(event.scheduled_for).to eq(Time.utc(2026, 12, 21, 15, 30))
    expect(service.warnings.pluck(:code)).to include("suggestion_taken")
  end

  it "takes the next open slot when there is no suggestion" do
    expect(approval.approve!.sole.scheduled_for).to eq(Time.utc(2026, 12, 21, 15, 30))
  end

  it "takes a time the person picks, and refuses one in the past", :aggregate_failures do
    expect(approval.approve!(at: "2026-12-23T20:15:00Z").sole.scheduled_for).to eq(Time.utc(2026, 12, 23, 20, 15))

    other = create(:draft, workspace: workspace, user: author, platform: "linkedin", agent_run: writer_run, approval_state: "waiting")
    expect { described_class.new(other, user: author).approve!(at: "2026-12-20T20:15:00Z") }
      .to raise_error(described_class::Refused, /future/)
  end

  it "refuses when the author has no account on the network, or the draft isn't waiting", :aggregate_failures do
    account.destroy!
    expect { approval.approve! }.to raise_error(described_class::Refused, /Connect your LinkedIn account/)

    draft.update!(approval_state: "approved")
    expect { approval.approve! }.to raise_error(described_class::Refused, /not waiting/)
  end

  it "never schedules on someone else's account" do
    stranger = member_of(workspace)
    theirs = create(:social_account, workspace: workspace, user: stranger, platform_name: "linkedin")
    expect { approval.approve!(social_account_id: theirs.id) }.to raise_error(described_class::Refused, /isn't one/)
  end

  it "turns a draft down with a note and schedules nothing", :aggregate_failures do
    approval.reject!(note: "  Not our news to share.  ")
    expect(draft.reload).to have_attributes(approval_state: "rejected", approval_note: "Not our news to share.",
                                            approved_by: author, scheduled_for: nil)
    expect(CalendarEvent.where(draft_id: draft.id)).to be_empty
  end

  it "records the person's verdict and how much they changed on the writer's trace", :aggregate_failures do
    allow(Ai::Evals).to receive(:record)
    draft.update!(content: "We shipped the new team calendar today.")
    approval.approve!

    expect(Ai::Evals).to have_received(:record) do |suite:, subject:, trace:, checks:|
      expect([suite, subject, trace.trace_id, trace.agent_run_id]).to eq(["human_review", draft.id, "trace-1", writer_run.id])
      expect(checks.map { |check| [check.name, check.passed] }).to eq([["approved", true], ["kept_as_written", true]])
      expect(checks.last.value).to be_between(0.01, 0.1)
    end
  end

  describe ".mark_scheduled" do
    it "approves a waiting agent draft its author scheduled from Compose" do
      described_class.mark_scheduled(draft, user: author, scheduled_for: 1.day.from_now)
      expect(draft.reload.approval_state).to eq("approved")
    end

    it "leaves other drafts alone" do
      plain = create(:draft, workspace: workspace, user: author)
      described_class.mark_scheduled(plain, user: author, scheduled_for: 1.day.from_now)
      expect(plain.reload.approval_state).to eq("none")
    end
  end
end
