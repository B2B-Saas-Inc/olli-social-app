# frozen_string_literal: true

require "rails_helper"

RSpec.describe "POST /ai/generate with a compose prompt", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }
  let(:headers) { auth_headers_for(owner) }
  let(:url) { "/v1/workspaces/#{workspace.slug}/ai/generate" }
  let(:service) { instance_double(Ai::ContentGenerationService) }
  let!(:prompt) { create(:compose_prompt, workspace: workspace, body: "Announce the deal.") }
  let(:context) do
    { participants: [{ name: "AEA", mention: "[AEA](https://www.linkedin.com/company/aea/)" }],
      facts: ["Raised $10M"], has_analysis: false, article_url: "https://example.com/a" }
  end

  before do
    allow(Ai::ContentGenerationService).to receive(:new).and_return(service)
    allow(service).to receive_messages(generate_from_prompt: { content: "Post", tokens_used: 77 },
                                       generate_post: { content: "Plain", tokens_used: 1 })
  end

  def generate(params)
    post url, params: params.to_json, headers: headers.merge("Content-Type" => "application/json")
  end

  it "uses the prompt body as instructions and the context as input, in the usual response shape" do
    generate(compose_prompt_id: prompt.id, context: context, platform: "linkedin")

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("content" => "Post", "tokens_used" => 77)
    expect(service).to have_received(:generate_from_prompt).with(
      prompt_body: "Announce the deal.", article_url: "https://example.com/a", platform: "linkedin",
      workspace: workspace, user: owner,
      context: hash_including("facts" => ["Raised $10M"], "has_analysis" => false,
                              "participants" => [{ "name" => "AEA", "mention" => "[AEA](https://www.linkedin.com/company/aea/)" }])
    )
    expect(service).not_to have_received(:generate_post)
  end

  it "follows the prompt body with its instructions" do
    prompt.update!(instructions: "Keep it under 100 words.")

    generate(compose_prompt_id: prompt.id, context: context)

    expect(service).to have_received(:generate_from_prompt).with(
      hash_including(prompt_body: "Announce the deal.\n\nKeep it under 100 words.")
    )
  end

  it "needs no topic, tone or length" do
    generate(compose_prompt_id: prompt.id)

    expect(response).to have_http_status(:ok)
  end

  it "prefers the top-level article_url over the one in the context" do
    generate(compose_prompt_id: prompt.id, article_url: "https://example.com/top", context: context)

    expect(service).to have_received(:generate_from_prompt).with(hash_including(article_url: "https://example.com/top"))
  end

  it "accepts a system prompt" do
    system_prompt = create(:compose_prompt, workspace: nil, is_system: true, body: "System body")

    generate(compose_prompt_id: system_prompt.id, context: context)

    expect(response).to have_http_status(:ok)
    expect(service).to have_received(:generate_from_prompt).with(hash_including(prompt_body: "System body"))
  end

  it "answers 404 for another workspace's prompt" do
    other = create(:compose_prompt, workspace: create(:workspace))

    generate(compose_prompt_id: other.id, context: context)

    expect(response).to have_http_status(:not_found)
    expect(service).not_to have_received(:generate_from_prompt)
  end

  it "answers 404 for an unknown prompt id" do
    generate(compose_prompt_id: SecureRandom.uuid)

    expect(response).to have_http_status(:not_found)
  end

  it "answers 422 for a context over 8 KB" do
    generate(compose_prompt_id: prompt.id, context: { facts: ["x" * 9000] })

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "code")).to eq("CONTEXT_TOO_LARGE")
    expect(service).not_to have_received(:generate_from_prompt)
  end

  it "answers 422 for a context that is not an object" do
    generate(compose_prompt_id: prompt.id, context: "just text")

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "code")).to eq("INVALID_CONTEXT")
  end

  it "answers 422 for an article_url that is not http(s)" do
    generate(compose_prompt_id: prompt.id, article_url: "javascript:alert(1)")

    expect(response).to have_http_status(:unprocessable_content)
  end

  it "leaves the existing topic path unchanged when no prompt is given" do
    generate(platform: "linkedin", topic: "AI")

    expect(response.parsed_body).to eq("content" => "Plain", "tokens_used" => 1)
    expect(service).to have_received(:generate_post).with(
      platform: "linkedin", topic: "AI", tone: "natural", length: "medium", workspace: workspace, user: owner
    )
  end
end
