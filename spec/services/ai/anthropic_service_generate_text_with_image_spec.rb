# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::AnthropicService, "#generate_text_with_image" do
  let(:breaker) { instance_double(CircuitBreaker).tap { |cb| allow(cb).to receive(:call).and_yield } }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GOOGLE_GEMINI_API_KEY").and_return("test-gemini-key")
    allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return("test-anthropic-key")
    allow(Rails.application.config).to receive(:circuit_breakers).and_return(gemini: breaker, anthropic: breaker)
    allow(Rails.cache).to receive(:read).and_return(nil)
    allow(Ai::Observability).to receive(:generation)
  end

  it "sends Claude the image as a base64 block ahead of the text" do
    request = stub_request(:post, "https://api.anthropic.com/v1/messages")
              .with do |req|
                content = JSON.parse(req.body).dig("messages", 0, "content")
                content[0] == { "type" => "image",
                                "source" => { "type" => "base64", "media_type" => "image/jpeg",
                                              "data" => Base64.strict_encode64("img") } } &&
                  content[1] == { "type" => "text", "text" => "Read it" }
              end
              .to_return(status: 200, headers: { "Content-Type" => "application/json" },
                         body: { content: [{ type: "text", text: "{}" }], usage: { input_tokens: 9, output_tokens: 3 } }.to_json)

    result = described_class.new.generate_text_with_image(prompt: "Read it", image: "img", media_type: "image/jpeg")

    expect(request).to have_been_made
    expect(result).to include(content: "{}", input_tokens: 9, output_tokens: 3)
  end
end
