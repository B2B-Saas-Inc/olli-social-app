# frozen_string_literal: true

require "rails_helper"

# Studio sends the picture inline; PostHog records that an image was there
# without its bytes.
RSpec.describe Ai::GeminiService, "#generate_text_with_image" do
  let(:breaker) { instance_double(CircuitBreaker).tap { |cb| allow(cb).to receive(:call).and_yield } }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GOOGLE_GEMINI_API_KEY").and_return("test-gemini-key")
    allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return("test-anthropic-key")
    allow(Rails.application.config).to receive(:circuit_breakers).and_return(gemini: breaker, anthropic: breaker)
    allow(Rails.cache).to receive(:read).and_return(nil)
    allow(Ai::Observability).to receive(:generation)
  end

  it "sends Gemini the image as inline data and asks for JSON" do
    request = stub_request(:post, %r{generativelanguage\.googleapis\.com/v1beta/models/.+:generateContent})
              .with do |req|
                body = JSON.parse(req.body)
                parts = body.dig("contents", 0, "parts")
                parts[0]["inline_data"] == { "mime_type" => "image/png", "data" => Base64.strict_encode64("img") } &&
                  parts[1]["text"] == "Read it" &&
                  body.dig("generationConfig", "responseMimeType") == "application/json"
              end
              .to_return(status: 200, headers: { "Content-Type" => "application/json" },
                         body: { candidates: [{ content: { parts: [{ text: "{}" }] } }],
                                 usageMetadata: { promptTokenCount: 7, candidatesTokenCount: 2 } }.to_json)

    result = described_class.new.generate_text_with_image(prompt: "Read it", image: "img", media_type: "image/png")

    expect(request).to have_been_made
    expect(result).to include(content: "{}", input_tokens: 7, output_tokens: 2)
    expect(Ai::Observability).to have_received(:generation)
      .with(hash_including(input: [{ role: "user", content: "[image/png image, 0 KB]\n\nRead it" }]))
  end
end
