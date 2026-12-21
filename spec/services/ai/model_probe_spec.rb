# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::ModelProbe do
  around do |example|
    keys = %w[ANTHROPIC_API_KEY GOOGLE_GEMINI_API_KEY GEMINI_API_KEY OPENAI_API_KEY]
    saved = keys.index_with { |k| ENV.fetch(k, nil) }
    ENV["ANTHROPIC_API_KEY"] = "sk-ant-test"
    ENV["GOOGLE_GEMINI_API_KEY"] = "gm-test"
    ENV["OPENAI_API_KEY"] = "sk-oai-test"
    example.run
  ensure
    saved.each { |k, v| ENV[k] = v }
  end

  it "accepts a model Anthropic serves, without sending a message" do
    stub = stub_request(:get, "https://api.anthropic.com/v1/models/claude-sonnet-5-6")
           .with(headers: { "X-Api-Key" => "sk-ant-test", "Anthropic-Version" => "2023-06-01" })
           .to_return(status: 200, body: { id: "claude-sonnet-5-6" }.to_json)

    result = described_class.call(provider: :anthropic, model: "claude-sonnet-5-6")

    expect(result).to be_ok
    expect(stub).to have_been_requested
  end

  it "reports a model Anthropic does not serve as not found" do
    stub_request(:get, "https://api.anthropic.com/v1/models/claude-sonnet-9-9").to_return(status: 404, body: "{}")

    result = described_class.call(provider: "anthropic", model: "claude-sonnet-9-9")

    expect(result).to be_not_found
    expect(result.message).to include("claude-sonnet-9-9")
  end

  it "sends the Gemini key in a header and requires generateContent" do
    stub_request(:get, "https://generativelanguage.googleapis.com/v1beta/models/gemini-9-pro")
      .with(headers: { "X-Goog-Api-Key" => "gm-test" })
      .to_return(status: 200, body: { supportedGenerationMethods: ["generateContent"] }.to_json)
    stub_request(:get, "https://generativelanguage.googleapis.com/v1beta/models/gemini-embedding-9")
      .to_return(status: 200, body: { supportedGenerationMethods: ["embedContent"] }.to_json)

    expect(described_class.call(provider: :gemini, model: "gemini-9-pro")).to be_ok
    expect(described_class.call(provider: :gemini, model: "gemini-embedding-9")).to be_not_found
  end

  it "checks OpenAI with a bearer token" do
    stub_request(:get, "https://api.openai.com/v1/models/gpt-7")
      .with(headers: { "Authorization" => "Bearer sk-oai-test" })
      .to_return(status: 200, body: { id: "gpt-7" }.to_json)

    expect(described_class.call(provider: :openai, model: "gpt-7")).to be_ok
  end

  it "cannot verify when the provider rejects our key or fails" do
    stub_request(:get, "https://api.anthropic.com/v1/models/claude-a-1").to_return(status: 401, body: "{}")
    stub_request(:get, "https://api.anthropic.com/v1/models/claude-b-1").to_return(status: 503, body: "")
    stub_request(:get, "https://api.anthropic.com/v1/models/claude-c-1").to_timeout

    %w[claude-a-1 claude-b-1 claude-c-1].each do |model|
      result = described_class.call(provider: :anthropic, model: model)
      expect(result.status).to eq(:unverifiable)
    end
  end

  it "cannot verify without an API key, and makes no request" do
    ENV["ANTHROPIC_API_KEY"] = nil

    result = described_class.call(provider: :anthropic, model: "claude-sonnet-5-6")

    expect(result.status).to eq(:unverifiable)
    expect(a_request(:any, /anthropic\.com/)).not_to have_been_made
  end

  it "refuses an id that is not shaped like the provider's, before any request" do
    ["claude-x/../../v1/messages", "gpt-6", "claude sonnet", ""].each do |model|
      expect(described_class.call(provider: :anthropic, model: model)).to be_not_found
    end
    expect(a_request(:any, /.*/)).not_to have_been_made
  end
end
