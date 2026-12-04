# frozen_string_literal: true

require "rails_helper"

RSpec.describe PosthogPromptsService do
  let(:url) { "https://us.posthog.com/api/environments/@current/llm_prompts/name/system_prompt/" }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:fetch).and_call_original
    { "POSTHOG_PERSONAL_API_KEY" => "phx_test", "POSTHOG_API_KEY" => "phc_test" }.each do |key, value|
      allow(ENV).to receive(:[]).with(key).and_return(value)
      allow(ENV).to receive(:fetch).with(key).and_return(value)
    end
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
  end

  def stub_prompt(status: 200, body: { prompt: "Write for {{platform}}", version: 3 })
    stub_request(:get, url).with(query: { token: "phc_test", label: "production" })
                           .to_return(status: status, body: body.to_json)
  end

  it "compiles the released prompt and links its version to the trace" do
    stub_prompt
    trace = Ai::Observability.start_trace(user: create(:user), workspace: create(:workspace), feature: "generate_post")

    result = described_class.resolve("system_prompt", default: "fallback", variables: { platform: 'a\0b' })

    expect(result).to eq('Write for a\0b')
    expect(trace.prompt).to eq(name: "system_prompt", version: 3)
  end

  it "uses the default and does not retry at once when the prompt is not released" do
    request = stub_prompt(status: 404, body: { detail: "Not found" })

    2.times { expect(described_class.resolve("system_prompt", default: "fallback")).to eq("fallback") }

    expect(request).to have_been_requested.once
  end
end
