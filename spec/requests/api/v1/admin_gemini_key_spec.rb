# frozen_string_literal: true

require "rails_helper"

# A key in the query string ends up in proxy and error logs. Moved to the
# x-goog-api-key header in 72c5d5e and 8f643c0, and lost in merge 2bc17b1.
RSpec.describe "Gemini API key", type: :request do
  let(:admin) { create(:user, :superadmin) }
  let(:requests) { [] }

  around do |example|
    previous = ENV.fetch("GEMINI_API_KEY", nil)
    ENV["GEMINI_API_KEY"] = "gm-secret"
    example.run
  ensure
    ENV["GEMINI_API_KEY"] = previous
  end

  before do
    stub_request(:any, /generativelanguage\.googleapis\.com/)
      .with { |request| requests << request }
      .to_return(status: 200, headers: { "Content-Type" => "application/json" },
                 body: { candidates: [{ content: { parts: [{ text: "OK" }] } }],
                         models: [{ name: "models/gemini-test", supportedGenerationMethods: ["generateContent"] }] }.to_json)
  end

  def expect_key_in_header_only
    expect(requests).not_to be_empty
    requests.each do |request|
      expect(request.uri.to_s).not_to include("gm-secret")
      expect(request.headers["X-Goog-Api-Key"]).to eq("gm-secret")
    end
  end

  it "is sent in a header when listing models" do
    get "/v1/admin/ai_config/models", params: { provider: "gemini" }, headers: auth_headers_for(admin)

    expect(response.parsed_body["data"]).to eq(["gemini-test"])
    expect_key_in_header_only
  end

  it "is sent in a header when testing the connection" do
    post "/v1/admin/ai_config/test", params: { provider: "gemini", model: "gemini-test" },
                                     headers: auth_headers_for(admin), as: :json

    expect(response.parsed_body.dig("data", "response_preview")).to eq("OK")
    expect_key_in_header_only
  end

  it "is sent in a header when generating text" do
    Ai::GeminiService.new.generate_text(prompt: "hello")

    expect_key_in_header_only
  end
end
