# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::WebhookEndpoints", type: :request do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/webhook_endpoints" }
  let(:url) { "https://hooks.example.com/olli" }

  def make_endpoint(**attributes)
    workspace.webhook_endpoints.create!({ url: url, events: %w[post.published post.failed] }.merge(attributes))
  end

  describe "POST /webhook_endpoints" do
    it "creates an endpoint and shows the secret once" do
      post base, params: { url: url, events: %w[post.failed] }, headers: auth_headers_for(owner)

      expect(response).to have_http_status(:created)
      data = response.parsed_body["data"]
      expect(data).to include("url" => url, "events" => %w[post.failed], "active" => true)
      expect(data["secret"]).to start_with("whsec_")
      expect(WebhookEndpoint.find(data["id"]).secret).to eq(data["secret"])

      get "#{base}/#{data["id"]}", headers: auth_headers_for(owner)
      expect(response.parsed_body["data"]).not_to have_key("secret")
    end

    it "defaults to both events" do
      post base, params: { url: url }, headers: auth_headers_for(owner)

      expect(response.parsed_body.dig("data", "events")).to contain_exactly("post.published", "post.failed")
    end

    it "refuses an http URL and unknown events with 422" do
      post base, params: { url: "http://hooks.example.com/x", events: %w[post.created] }, headers: auth_headers_for(owner)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "details")).to include("url", "events")
      expect(WebhookEndpoint.count).to eq(0)
    end

    it "allows a workspace admin and refuses a member" do
      post base, params: { url: url }, headers: auth_headers_for(admin)
      expect(response).to have_http_status(:created)

      post base, params: { url: url }, headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)
    end

    it "requires sign in" do
      post base, params: { url: url }

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "GET /webhook_endpoints" do
    it "lists the workspace's endpoints without secrets, for admins only" do
      endpoint = make_endpoint
      create(:workspace).webhook_endpoints.create!(url: url, events: %w[post.failed])

      get base, headers: auth_headers_for(owner)

      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data.pluck("id")).to eq([endpoint.id])
      expect(data.first).not_to have_key("secret")

      get base, headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "PATCH /webhook_endpoints/:id" do
    it "updates url, events and active but never the secret" do
      endpoint = make_endpoint
      old_secret = endpoint.secret

      patch "#{base}/#{endpoint.id}", params: { active: false, events: %w[post.published], secret: "whsec_mine" },
                                      headers: auth_headers_for(owner)

      expect(response).to have_http_status(:ok)
      expect(endpoint.reload).to have_attributes(active: false, events: %w[post.published], secret: old_secret)
    end

    it "validates" do
      endpoint = make_endpoint

      patch "#{base}/#{endpoint.id}", params: { url: "http://nope.example.com" }, headers: auth_headers_for(owner)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "cannot reach another workspace's endpoint" do
      other = create(:workspace).webhook_endpoints.create!(url: url, events: %w[post.failed])

      patch "#{base}/#{other.id}", params: { active: false }, headers: auth_headers_for(owner)

      expect(response).to have_http_status(:not_found)
      expect(other.reload.active).to be(true)
    end
  end

  describe "DELETE /webhook_endpoints/:id" do
    it "removes the endpoint" do
      endpoint = make_endpoint

      expect { delete "#{base}/#{endpoint.id}", headers: auth_headers_for(owner) }.to change(WebhookEndpoint, :count).by(-1)

      expect(response).to have_http_status(:no_content)
    end

    it "is refused for a member" do
      endpoint = make_endpoint

      delete "#{base}/#{endpoint.id}", headers: auth_headers_for(member)

      expect(response).to have_http_status(:forbidden)
      expect(WebhookEndpoint.count).to eq(1)
    end
  end

  describe "POST /webhook_endpoints/:id/test" do
    it "queues a signed sample delivery that is not retried" do
      endpoint = make_endpoint

      expect { post "#{base}/#{endpoint.id}/test", headers: auth_headers_for(owner) }.to have_enqueued_job(DeliverWebhookJob)

      expect(response).to have_http_status(:accepted)
      delivery = endpoint.deliveries.last
      expect(delivery.payload).to include("test" => true, "event" => "post.published")
      expect(response.parsed_body.dig("data", "request_id")).to eq(delivery.request_id)
    end

    it "is refused for a member" do
      endpoint = make_endpoint

      post "#{base}/#{endpoint.id}/test", headers: auth_headers_for(member)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "with an API key" do
    include_context "with every module on"

    it "manages endpoints for a workspace on a plan with API access" do
      put_on_plan(workspace, "team")
      token = ApiKey.generate_for(owner, name: "k").fetch(:token)

      post base, params: { url: url }, headers: { "X-API-Key" => token }

      expect(response).to have_http_status(:created)
    end
  end
end
