# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::Jev::Client do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:url) { "https://api.typesafe.ai/v1/systemone" }
  let(:client) { described_class.new(api_key: "test-key") }
  let(:questions) do
    [
      Ai::Jev::Question.noul(:invented_fact, "Does `post` state a fact that is missing from `sources`?"),
      Ai::Jev::Question.choice(:opening, "How does `post` open?",
                               { "story" => "With something that happened", "claim" => "With a claim" }),
      Ai::Jev::Question.score(:specific, "How specific is `post`?", ["Vague", "Some detail", "Concrete detail"])
    ]
  end
  let(:reply) do
    {
      model: "jev-1.16.0",
      answers: {
        invented_fact: { type: "noul", noul: 0.12 },
        opening: { type: "choice", choice: "story", confidence: 0.8, probabilities: { story: 0.9, claim: 0.1 } },
        specific: { type: "score", score: 1.7, confidence: 0.55, probabilities: { "0" => 0.1, "1" => 0.1, "2" => 0.8 } }
      },
      usage: { input_tokens: 2_000_000, output_tokens: 12 }
    }
  end

  before do
    allow(PosthogService).to receive(:enabled?).and_return(true)
    allow(Rails.application.config).to receive(:circuit_breakers).and_return({})
  end

  def generations
    enqueued_jobs.select { |job| job["job_class"] == "PosthogEventJob" }
                 .map { |job| ActiveJob::Arguments.deserialize(job["arguments"]).first }
                 .select { |args| args[:event] == "$ai_generation" }
                 .map { |args| args[:properties].to_h.stringify_keys }
  end

  it "asks every question in one request and returns typed answers" do
    stub = stub_request(:post, url)
           .with(headers: { "Authorization" => "Bearer test-key" },
                 body: hash_including("model" => "jev-1.16.0", "state" => { "post" => "Hi" },
                                      "questions" => hash_including(
                                        "invented_fact" => { "type" => "noul", "instructions" => questions[0].instructions },
                                        "specific" => hash_including("criteria" => ["Vague", "Some detail", "Concrete detail"])
                                      )))
           .to_return(status: 200, body: reply.to_json)

    result = client.ask(state: { post: "Hi" }, questions: questions)

    expect(stub).to have_been_requested
    expect(result[:invented_fact]).to have_attributes(type: "noul", value: 0.12)
    expect(result[:invented_fact].yes?).to be(false)
    expect(result[:opening]).to have_attributes(value: "story", confidence: 0.8)
    expect(result[:specific].value).to eq(1.7)
  end

  it "records the call with its cost, which PostHog cannot price itself" do
    stub_request(:post, url).to_return(status: 200, body: reply.to_json)
    travel_to(Date.new(2026, 12, 17)) { client.ask(state: "Hi", questions: questions) }

    expect(generations.first).to include("$ai_provider" => "typesafe", "$ai_model" => "jev-1.16.0",
                                         "$ai_input_tokens" => 2_000_000, "$ai_output_tokens" => 0,
                                         "$ai_input_cost_usd" => 0.042, "$ai_total_cost_usd" => 0.042)
  end

  it "charges the full price from 2027" do
    expect(Ai::Jev.input_cost_usd(1_000_000, on: Date.new(2026, 12, 31))).to eq(0.021)
    expect(Ai::Jev.input_cost_usd(1_000_000, on: Date.new(2027, 1, 1))).to eq(0.042)
  end

  it "is unavailable without a key, when busy or when down, and records the failure" do
    expect { described_class.new(api_key: nil).ask(state: "Hi", questions: questions) }
      .to raise_error(Ai::Jev::Unavailable)

    stub_request(:post, url).to_return(status: 503, body: "busy")
    expect { client.ask(state: "Hi", questions: questions) }.to raise_error(Ai::Jev::Unavailable, /503/)
    expect(generations.last).to include("$ai_provider" => "typesafe", "$ai_is_error" => true)
  end

  it "raises an error when Jev refuses the request" do
    stub_request(:post, url).to_return(status: 422, body: { detail: "bad question" }.to_json)

    expect { client.ask(state: "Hi", questions: questions) }.to raise_error(Ai::Jev::Error, /422/)
  end

  it "needs at least two options for a choice and two levels for a score" do
    expect { Ai::Jev::Question.choice(:x, "?", { "a" => "A" }) }.to raise_error(ArgumentError)
    expect { Ai::Jev::Question.score(:x, "?", ["Low"]) }.to raise_error(ArgumentError)
  end
end
