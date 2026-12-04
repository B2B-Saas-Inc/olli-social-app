# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::PixelConfigs snippet", type: :request do
  include_context "with every module on"

  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:pixel) { PixelConfig.create!(workspace: workspace, domain: "example.com") }
  let(:snippet_path) { "/v1/workspaces/#{workspace.id}/pixel_configs/#{pixel.id}/snippet" }

  def subscribe(target, slug)
    plan = SubscriptionPlan.find_or_create_by!(slug: slug) do |p|
      p.name = slug.titleize
      p.price_per_user_cents = 2900
      p.active = true
      p.features = []
      p.limits = {}
    end
    WorkspaceSubscription.create!(workspace: target, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900)
  end

  def fetch_snippet
    get snippet_path, headers: auth_headers_for(user)
    response.parsed_body["snippet"]
  end

  def url_in(snippet, variable)
    snippet[/var #{variable}='([^']+)'/, 1]
  end

  def with_env(name, value)
    original = ENV.fetch(name, nil)
    ENV[name] = value
    yield
  ensure
    ENV[name] = original
  end

  before { subscribe(workspace, "team") }

  describe "GET /v1/workspaces/:workspace_id/pixel_configs/:id/snippet" do
    it "returns the snippet and pixel_id at the top level, as the web app reads them" do
      get snippet_path, headers: auth_headers_for(user)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.keys).to contain_exactly("snippet", "pixel_id")
      expect(response.parsed_body["pixel_id"]).to eq(pixel.pixel_id)
      expect(response.parsed_body["snippet"]).to include("<script>", pixel.pixel_id)
    end

    it "points the snippet at the public pixel routes" do
      snippet = fetch_snippet
      track_url = url_in(snippet, "trackUrl")
      identify_url = url_in(snippet, "identifyUrl")

      expect(track_url).to eq("http://www.example.com/v1/pixel/#{pixel.pixel_id}/track.gif")
      expect(identify_url).to eq("http://www.example.com/v1/pixel/#{pixel.pixel_id}/identify")
      expect(Rails.application.routes.recognize_path(track_url, method: :get))
        .to include(controller: "api/v1/pixel", action: "track", pixel_id: pixel.pixel_id)
      expect(Rails.application.routes.recognize_path(identify_url, method: :post))
        .to include(controller: "api/v1/pixel", action: "identify", pixel_id: pixel.pixel_id)
    end

    ["https://api.example.test", "https://api.example.test/", "https://api.example.test/v1"].each do |configured|
      it "uses API_BASE_URL=#{configured} as the public API host" do
        with_env("API_BASE_URL", configured) do
          expect(url_in(fetch_snippet, "trackUrl"))
            .to eq("https://api.example.test/v1/pixel/#{pixel.pixel_id}/track.gif")
        end
      end
    end

    it "uses api.ollisocial.com in production, whatever host the request came in on" do
      allow(Rails.env).to receive(:production?).and_return(true)

      with_env("API_BASE_URL", nil) do
        expect(url_in(fetch_snippet, "identifyUrl"))
          .to eq("https://api.ollisocial.com/v1/pixel/#{pixel.pixel_id}/identify")
      end
    end

    it "does not return another workspace's pixel" do
      other = create(:workspace)
      foreign = PixelConfig.create!(workspace: other, domain: "other.example")

      get "/v1/workspaces/#{workspace.id}/pixel_configs/#{foreign.id}/snippet", headers: auth_headers_for(user)

      expect(response).to have_http_status(:not_found)
    end

    it "requires authentication" do
      get snippet_path

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "the requests the snippet makes" do
    let(:snippet) { fetch_snippet }

    it "records a page view from the tracking URL" do
      path = URI(url_in(snippet, "trackUrl")).path

      perform_enqueued_jobs do
        get path, params: { visitor_id: "v_abc", url: "https://example.com/pricing", referrer: "" }
      end

      expect(response).to have_http_status(:ok)
      expect(PageView.where(pixel_id: pixel.pixel_id, visitor_id: "v_abc").count).to eq(1)
    end

    # A cross-origin sendBeacon only gets through without credentialed CORS when
    # the body is a CORS-safelisted type, and Rails does not parse JSON sent as
    # text/plain, which is what sendBeacon uses for a string.
    it "sends identify as a form-encoded body" do
      expect(snippet).to include("new URLSearchParams()")
      expect(snippet).to include("navigator.sendBeacon(identifyUrl,body)")
      expect(snippet).not_to include("JSON.stringify")
    end

    it "identifies a visitor from that body" do
      path = URI(url_in(snippet, "identifyUrl")).path

      post path,
           params: URI.encode_www_form(visitor_id: "v_abc", email: "ada@example.com"),
           headers: { "Content-Type" => "application/x-www-form-urlencoded;charset=UTF-8" }

      expect(response).to have_http_status(:ok)
      expect(VisitorSession.find_by(workspace: workspace, visitor_id: "v_abc").email).to eq("ada@example.com")
    end
  end
end
