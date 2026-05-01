# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Ai::Workspaces", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner)     { workspace.owner }
  let(:headers)   { auth_headers_for(owner) }
  let(:base_url)  { "/v1/workspaces/#{workspace.slug}/ai" }

  # Shared service stubs -------------------------------------------------------
  let(:content_service) { instance_double(Ai::ContentGenerationService) }
  let(:campaign_service) { instance_double(Ai::CampaignGenerationService) }

  before do
    allow(Ai::ContentGenerationService).to receive(:new).and_return(content_service)
    allow(Ai::CampaignGenerationService).to receive(:new).and_return(campaign_service)
  end

  # ---------------------------------------------------------------------------
  # POST /ai/generate
  # ---------------------------------------------------------------------------
  describe "POST /ai/generate" do
    let(:url) { "#{base_url}/generate" }
    let(:valid_params) { { platform: "linkedin", topic: "AI trends", tone: "professional", length: "medium" } }
    let(:service_result) { { content: "Generated post content", tokens_used: 42 } }

    before { allow(content_service).to receive(:generate_post).and_return(service_result) }

    it "returns 200 with content and tokens_used" do
      post url, params: valid_params, headers: headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["content"]).to eq("Generated post content")
      expect(body["tokens_used"]).to eq(42)
    end

    it "passes correct params to the service" do
      post url, params: valid_params, headers: headers
      expect(content_service).to have_received(:generate_post).with(
        platform: "linkedin",
        topic: "AI trends",
        tone: "professional",
        length: "medium",
        workspace: workspace,
        user: owner
      )
    end

    it "defaults tone to professional and length to medium" do
      post url, params: { platform: "linkedin", topic: "AI trends" }, headers: headers
      expect(content_service).to have_received(:generate_post).with(
        hash_including(tone: "professional", length: "medium")
      )
    end

    it "returns 401 without authentication" do
      post url, params: valid_params
      expect(response).to have_http_status(:unauthorized)
    end

    context "when AI quota is exceeded" do
      before do
        allow(content_service).to receive(:generate_post)
          .and_raise(Ai::BaseService::QuotaExceededError, "Quota exceeded")
      end

      it "returns 429 with ai_quota_exceeded error" do
        post url, params: valid_params, headers: headers
        expect(response).to have_http_status(:too_many_requests)
        expect(response.parsed_body["error"]).to eq("ai_quota_exceeded")
      end
    end

    context "when AI provider fails" do
      before do
        allow(content_service).to receive(:generate_post)
          .and_raise(Ai::BaseService::ProviderError, "Provider down")
      end

      it "returns 503 with ai_provider_error" do
        post url, params: valid_params, headers: headers
        expect(response).to have_http_status(:service_unavailable)
        expect(response.parsed_body["error"]).to eq("ai_provider_error")
      end
    end

    context "when rate limited by provider" do
      before do
        allow(content_service).to receive(:generate_post)
          .and_raise(Ai::BaseService::RateLimitError, "Rate limited")
      end

      it "returns 429 with ai_rate_limited error" do
        post url, params: valid_params, headers: headers
        expect(response).to have_http_status(:too_many_requests)
        expect(response.parsed_body["error"]).to eq("ai_rate_limited")
      end
    end

    context "when network error occurs" do
      before do
        allow(content_service).to receive(:generate_post)
          .and_raise(Faraday::ConnectionFailed, "Connection refused")
      end

      it "returns 503 with ai_network_error" do
        post url, params: valid_params, headers: headers
        expect(response).to have_http_status(:service_unavailable)
        expect(response.parsed_body["error"]).to eq("ai_network_error")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # POST /ai/improve
  # ---------------------------------------------------------------------------
  describe "POST /ai/improve" do
    let(:url) { "#{base_url}/improve" }
    let(:valid_params) { { content: "Original post", instruction: "Make it shorter", platform: "linkedin" } }
    let(:service_result) { { content: "Improved post content" } }

    before { allow(content_service).to receive(:improve_post).and_return(service_result) }

    it "returns 200 with content (no tokens_used)" do
      post url, params: valid_params, headers: headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["content"]).to eq("Improved post content")
      expect(body).not_to have_key("tokens_used")
    end

    it "passes instruction (singular) and platform to service" do
      post url, params: valid_params, headers: headers
      expect(content_service).to have_received(:improve_post).with(
        content: "Original post",
        instruction: "Make it shorter",
        platform: "linkedin",
        workspace: workspace,
        user: owner
      )
    end

    it "returns 401 without authentication" do
      post url, params: valid_params
      expect(response).to have_http_status(:unauthorized)
    end
  end

  # ---------------------------------------------------------------------------
  # POST /ai/variations
  # ---------------------------------------------------------------------------
  describe "POST /ai/variations" do
    let(:url) { "#{base_url}/variations" }
    let(:valid_params) { { content: "Original post", count: 3, platform: "linkedin" } }
    let(:service_result) { [{ content: "Variation 1" }, { content: "Variation 2" }, { content: "Variation 3" }] }

    before { allow(content_service).to receive(:generate_variations).and_return(service_result) }

    it "returns 200 with variations array (no tokens_used)" do
      post url, params: valid_params, headers: headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["variations"]).to be_an(Array)
      expect(body["variations"].length).to eq(3)
      expect(body["variations"].first["content"]).to eq("Variation 1")
      expect(body).not_to have_key("tokens_used")
    end

    it "passes platform and count to service" do
      post url, params: valid_params, headers: headers
      expect(content_service).to have_received(:generate_variations).with(
        content: "Original post",
        count: 3,
        platform: "linkedin",
        workspace: workspace,
        user: owner
      )
    end

    it "defaults count to 3" do
      post url, params: { content: "Original post", platform: "linkedin" }, headers: headers
      expect(content_service).to have_received(:generate_variations).with(
        hash_including(count: 3)
      )
    end

    it "returns 401 without authentication" do
      post url, params: valid_params
      expect(response).to have_http_status(:unauthorized)
    end
  end

  # ---------------------------------------------------------------------------
  # POST /ai/hashtags
  # ---------------------------------------------------------------------------
  describe "POST /ai/hashtags" do
    let(:url) { "#{base_url}/hashtags" }
    let(:valid_params) { { content: "Post about AI", platform: "linkedin" } }
    let(:service_result) { ["#AI", "#MachineLearning", "#TechTrends"] }

    before { allow(content_service).to receive(:generate_hashtags).and_return(service_result) }

    it "returns 200 with hashtags array (no tokens_used)" do
      post url, params: valid_params, headers: headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["hashtags"]).to eq(["#AI", "#MachineLearning", "#TechTrends"])
      expect(body).not_to have_key("tokens_used")
    end

    it "calls generate_hashtags (not suggest_hashtags) with platform" do
      post url, params: valid_params, headers: headers
      expect(content_service).to have_received(:generate_hashtags).with(
        content: "Post about AI",
        platform: "linkedin",
        workspace: workspace,
        user: owner
      )
    end

    it "returns 401 without authentication" do
      post url, params: valid_params
      expect(response).to have_http_status(:unauthorized)
    end
  end

  # ---------------------------------------------------------------------------
  # POST /ai/analyze
  # ---------------------------------------------------------------------------
  describe "POST /ai/analyze" do
    let(:url) { "#{base_url}/analyze" }
    let(:valid_params) { { content: "My post content", platform: "linkedin" } }
    let(:service_result) do
      {
        score: 85,
        suggestions: ["Add a CTA", "Shorten the intro"],
        strengths: ["Strong hook", "Good readability"]
      }
    end

    before { allow(content_service).to receive(:analyze_post).and_return(service_result) }

    it "returns 200 with score, suggestions, and strengths (no analysis wrapper, no tokens_used)" do
      post url, params: valid_params, headers: headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["score"]).to eq(85)
      expect(body["suggestions"]).to eq(["Add a CTA", "Shorten the intro"])
      expect(body["strengths"]).to eq(["Strong hook", "Good readability"])
      expect(body).not_to have_key("analysis")
      expect(body).not_to have_key("tokens_used")
    end

    it "passes platform to analyze_post" do
      post url, params: valid_params, headers: headers
      expect(content_service).to have_received(:analyze_post).with(
        content: "My post content",
        platform: "linkedin",
        workspace: workspace,
        user: owner
      )
    end

    it "returns 401 without authentication" do
      post url, params: valid_params
      expect(response).to have_http_status(:unauthorized)
    end
  end

  # ---------------------------------------------------------------------------
  # POST /ai/campaign_generate
  # ---------------------------------------------------------------------------
  describe "POST /ai/campaign_generate" do
    let(:campaign) { create(:campaign, workspace: workspace) }
    let(:url) { "#{base_url}/campaign_generate" }
    let(:valid_params) do
      {
        campaign_id: campaign.id,
        snippet_body: "Check out our new product",
        is_dm: false,
        platform: "linkedin",
        prompt: "Focus on ROI"
      }
    end
    let(:recommendations) do
      [
        { "content" => "Post 1", "platform" => "linkedin", "explanation" => "Hook-based", "suggestedAssets" => [] },
        { "content" => "Post 2", "platform" => "linkedin", "explanation" => "Story-based", "suggestedAssets" => [] },
        { "content" => "Post 3", "platform" => "linkedin", "explanation" => "Data-driven", "suggestedAssets" => [] }
      ]
    end
    let(:service_result) { { recommendations: recommendations, tokens_used: 150 } }

    before { allow(campaign_service).to receive(:generate_for_campaign).and_return(service_result) }

    it "returns 200 with recommendations and tokens_used" do
      post url, params: valid_params, headers: headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["recommendations"]).to be_an(Array)
      expect(body["recommendations"].length).to eq(3)
      expect(body["recommendations"].first["content"]).to eq("Post 1")
      expect(body["recommendations"].first["platform"]).to eq("linkedin")
      expect(body["recommendations"].first["explanation"]).to eq("Hook-based")
      expect(body["tokens_used"]).to eq(150)
    end

    it "uses CampaignGenerationService (not ContentService) with correct method" do
      post url, params: valid_params, headers: headers
      expect(campaign_service).to have_received(:generate_for_campaign).with(
        campaign: campaign,
        snippet_body: "Check out our new product",
        is_dm: false,
        platform: "linkedin",
        optional_prompt: "Focus on ROI",
        user: owner,
        workspace: workspace
      )
    end

    it "returns 401 without authentication" do
      post url, params: valid_params
      expect(response).to have_http_status(:unauthorized)
    end

    context "when campaign is not found" do
      it "returns 404" do
        post url, params: valid_params.merge(campaign_id: "nonexistent-uuid"), headers: headers
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when quota is exceeded" do
      before do
        allow(campaign_service).to receive(:generate_for_campaign)
          .and_raise(Ai::BaseService::QuotaExceededError, "Quota exceeded")
      end

      it "returns 429" do
        post url, params: valid_params, headers: headers
        expect(response).to have_http_status(:too_many_requests)
        expect(response.parsed_body["error"]).to eq("ai_quota_exceeded")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # GET /ai/usage
  # ---------------------------------------------------------------------------
  describe "GET /ai/usage" do
    let(:url) { "#{base_url}/usage" }

    it "returns 200 with usage data" do
      get url, headers: headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["data"]).to include("total_requests", "total_tokens", "total_cost_cents")
    end

    it "returns 401 without authentication" do
      get url
      expect(response).to have_http_status(:unauthorized)
    end
  end

  # ---------------------------------------------------------------------------
  # Cross-cutting: error handling does not mask programmer errors
  # ---------------------------------------------------------------------------
  describe "error handling" do
    it "does not rescue NoMethodError (programmer error)" do
      allow(content_service).to receive(:generate_post).and_raise(NoMethodError, "undefined method")
      expect do
        post "#{base_url}/generate", params: { platform: "linkedin", topic: "test" }, headers: headers
      end.to raise_error(NoMethodError)
    end

    it "does not rescue NameError (programmer error)" do
      allow(content_service).to receive(:generate_post).and_raise(NameError, "uninitialized constant")
      expect do
        post "#{base_url}/generate", params: { platform: "linkedin", topic: "test" }, headers: headers
      end.to raise_error(NameError)
    end

    context "when JSON::ParserError occurs" do
      before do
        allow(content_service).to receive(:generate_post)
          .and_raise(JSON::ParserError, "unexpected token")
      end

      it "returns 422 with ai_parse_error" do
        post "#{base_url}/generate", params: { platform: "linkedin", topic: "test" }, headers: headers
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["error"]).to eq("ai_parse_error")
      end
    end
  end
end
