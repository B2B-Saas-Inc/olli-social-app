# frozen_string_literal: true

require "rails_helper"

RSpec.describe Recurring::PromptEvalWatchJob do
  include ActiveJob::TestHelper

  let(:released) { { "linkedin" => 3, "twitter" => 1 } }

  before do
    allow(PosthogPromptsService).to receive(:configured?).and_return(true)
    allow(Ai::Jev).to receive(:enabled?).and_return(true)
    allow(PosthogPromptsService).to receive(:released) do |name|
      number = released[name.delete_prefix("agent_writer_")]
      number && { "template" => "v#{number}", "version" => number }
    end
    allow(PosthogPromptsService).to receive(:version) { |_name, number| { "template" => "v#{number}", "version" => number } }
  end

  it "evaluates each newly released version once, against the version the writers use", :aggregate_failures do
    expect { described_class.perform_now }.to have_enqueued_job(Agents::PromptEvalJob).twice
    expect(PromptEval.where(baseline_version: nil).pluck(:prompt_name, :version))
      .to contain_exactly(["agent_writer_linkedin", 3], ["agent_writer_twitter", 1])
    expect { described_class.perform_now }.not_to have_enqueued_job(Agents::PromptEvalJob)

    PromptEval.find_by(version: 3).update!(status: "passed", finished_at: Time.current)
    released["linkedin"] = 4
    expect { described_class.perform_now }.to have_enqueued_job(Agents::PromptEvalJob).once
    expect(PromptEval.find_by(version: 4)).to have_attributes(baseline_version: 3, status: "running")
  end

  it "does nothing without PostHog prompts or Jev" do
    allow(Ai::Jev).to receive(:enabled?).and_return(false)
    described_class.perform_now
    expect(PromptEval.count).to eq(0)
  end
end
