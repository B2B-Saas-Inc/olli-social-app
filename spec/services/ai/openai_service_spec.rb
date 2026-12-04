# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::OpenaiService do
  # ------------------------------------------------------------------ #
  # Helpers                                                             #
  # ------------------------------------------------------------------ #
  let(:fake_circuit_breaker) do
    instance_double(CircuitBreaker).tap do |cb|
      allow(cb).to receive(:call).and_yield
    end
  end

  let(:responses_endpoint) { %r{api\.openai\.com/v1/responses} }

  # A reasoning item precedes the answer in real replies, so the fixture
  # includes one to prove it is skipped.
  let(:reply_body) do
    {
      status: "completed",
      output: [
        { type: "reasoning", id: "rs_1", summary: [] },
        { type: "message", role: "assistant", content: [{ type: "output_text", text: "Hello" }] }
      ],
      usage: { input_tokens: 10, output_tokens: 5 }
    }
  end

  def stub_reply(body, http_status: 200)
    stub_request(:post, responses_endpoint)
      .to_return(status: http_status, body: body.to_json, headers: { "Content-Type" => "application/json" })
  end

  def sent_body
    body = nil
    expect(a_request(:post, responses_endpoint).with { |req| body = JSON.parse(req.body) }).to have_been_made
    body
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:[]).with("OPENAI_API_KEY").and_return("test-openai-key")

    breakers = { gemini: instance_double(CircuitBreaker), openai: fake_circuit_breaker }
    allow(Rails.application.config).to receive(:circuit_breakers).and_return(breakers)

    # Stub cache reads so resolved_provider / resolved_model don't fail
    allow(Rails.cache).to receive(:read).and_return(nil)
  end

  # ------------------------------------------------------------------ #
  # Circuit-breaker wiring                                              #
  # ------------------------------------------------------------------ #
  describe "circuit breaker wiring" do
    it "delegates API calls through the :openai circuit breaker" do
      stub_reply(reply_body)

      described_class.new.generate_text(prompt: "Hi")

      expect(fake_circuit_breaker).to have_received(:call).once
    end
  end

  # ------------------------------------------------------------------ #
  # API key resolution                                                  #
  # ------------------------------------------------------------------ #
  describe "API key resolution" do
    it "sends OPENAI_API_KEY as a bearer token" do
      stub_reply(reply_body)

      described_class.new.generate_text(prompt: "Hi")

      expect(a_request(:post, responses_endpoint).with(headers: { "Authorization" => "Bearer test-openai-key" }))
        .to have_been_made
    end

    it "raises ProviderError when OPENAI_API_KEY is blank" do
      allow(ENV).to receive(:[]).with("OPENAI_API_KEY").and_return("  ")

      expect { described_class.new }.to raise_error(Ai::BaseService::ProviderError, /OpenAI API key not configured/)
    end
  end

  # ------------------------------------------------------------------ #
  # Request shape                                                       #
  # ------------------------------------------------------------------ #
  describe "request shape" do
    before { stub_reply(reply_body) }

    it "asks the default model for a reply with room to reason" do
      described_class.new.generate_text(prompt: "Hi", max_tokens: 1024)

      expect(sent_body).to include(
        "model" => Ai::ModelCatalog.default_model(:openai),
        "input" => "Hi",
        "max_output_tokens" => 1024 + described_class::REASONING_HEADROOM_TOKENS,
        "reasoning" => { "effort" => described_class::REASONING_EFFORT },
        "store" => false
      )
    end

    it "does not send temperature" do
      described_class.new.generate_text(prompt: "Hi", temperature: 0.3)

      expect(sent_body).not_to have_key("temperature")
    end

    it "sends the system prompt as instructions" do
      described_class.new.generate_text(prompt: "Hi", system_prompt: "Be brief.")

      expect(sent_body).to include("instructions" => "Be brief.")
    end

    it "uses the model saved in the admin config" do
      allow(Rails.cache).to receive(:read).with("ai_config:primary_provider").and_return("openai")
      allow(Rails.cache).to receive(:read).with("ai_config:primary_model").and_return("gpt-6-luna")

      described_class.new.generate_text(prompt: "Hi")

      expect(sent_body).to include("model" => "gpt-6-luna")
    end
  end

  # ------------------------------------------------------------------ #
  # Reply handling                                                      #
  # ------------------------------------------------------------------ #
  describe "reply handling" do
    it "returns the visible text and token counts" do
      stub_reply(reply_body)

      result = described_class.new.generate_text(prompt: "Hi", system_prompt: "Be brief.")

      expect(result).to include(content: "Hello", output_content: "Hello", input_tokens: 10, output_tokens: 5)
      expect(result[:input_messages]).to eq(
        [{ role: "system", content: "Be brief." }, { role: "user", content: "Hi" }]
      )
    end

    it "raises ProviderError when the token limit is spent before any text" do
      stub_reply(
        {
          status: "incomplete",
          incomplete_details: { reason: "max_output_tokens" },
          output: [{ type: "reasoning", id: "rs_1", summary: [] }],
          usage: { input_tokens: 10, output_tokens: 9216 }
        }
      )

      expect { described_class.new.generate_text(prompt: "Hi") }
        .to raise_error(Ai::BaseService::ProviderError, /no text \(max_output_tokens\)/)
    end

    it "raises ProviderError with the API's message on a client error" do
      stub_reply({ error: { message: "The model `nope` does not exist" } }, http_status: 404)

      expect { described_class.new.generate_text(prompt: "Hi") }
        .to raise_error(Ai::BaseService::ProviderError, /client error \(404\): The model `nope` does not exist/)
    end
  end

  # ------------------------------------------------------------------ #
  # JSON generation                                                     #
  # ------------------------------------------------------------------ #
  describe "#generate_json" do
    def json_reply(text)
      reply_body.merge(output: [{ type: "message", role: "assistant", content: [{ type: "output_text", text: text }] }])
    end

    it "parses JSON wrapped in a markdown fence" do
      stub_reply(json_reply("```json\n{\"score\": 7}\n```"))

      expect(described_class.new.generate_json(prompt: "Score it", schema: { type: "object" })).to eq("score" => 7)
    end

    it "asks again when the first reply is not JSON" do
      stub_request(:post, responses_endpoint).to_return(
        { status: 200, body: json_reply("Sure! Here you go.").to_json },
        { status: 200, body: json_reply("{\"score\": 7}").to_json }
      )

      expect(described_class.new.generate_json(prompt: "Score it", schema: { type: "object" })).to eq("score" => 7)
      expect(a_request(:post, responses_endpoint)).to have_been_made.twice
    end
  end
end
