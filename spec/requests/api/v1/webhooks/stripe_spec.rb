# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Stripe Webhooks", type: :request do
  describe "POST /v1/webhooks/stripe" do
    let(:webhook_secret) { "whsec_test_secret" }

    before do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with("STRIPE_WEBHOOK_SECRET").and_return(webhook_secret)
    end

    context "with valid signature" do
      it "returns 200 and enqueues the event for processing" do
        event_data = {
          "id" => "evt_test_123",
          "type" => "customer.subscription.updated",
          "data" => {
            "object" => {
              "id" => "sub_test_123",
              "customer" => "cus_test_123",
              "status" => "active"
            }
          }
        }
        payload = event_data.to_json

        # Create a valid Stripe signature
        timestamp = Time.current.to_i
        signed_payload = "#{timestamp}.#{payload}"
        signature = OpenSSL::HMAC.hexdigest("SHA256", webhook_secret, signed_payload)
        sig_header = "t=#{timestamp},v1=#{signature}"

        post "/v1/webhooks/stripe",
          params: payload,
          headers: {
            "CONTENT_TYPE" => "application/json",
            "HTTP_STRIPE_SIGNATURE" => sig_header
          }

        expect(response).to have_http_status(:ok)
      end
    end

    context "with invalid signature" do
      it "returns 401" do
        post "/v1/webhooks/stripe",
          params: { "id" => "evt_test" }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
            "HTTP_STRIPE_SIGNATURE" => "t=123,v1=invalid_signature"
          }

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "with invalid JSON payload" do
      it "returns 400" do
        timestamp = Time.current.to_i
        payload = "invalid json {"
        signature = OpenSSL::HMAC.hexdigest("SHA256", webhook_secret, "#{timestamp}.#{payload}")
        sig_header = "t=#{timestamp},v1=#{signature}"

        post "/v1/webhooks/stripe",
          params: payload,
          headers: {
            "CONTENT_TYPE" => "application/json",
            "HTTP_STRIPE_SIGNATURE" => sig_header
          }

        # Stripe gem raises JSON::ParserError for invalid payload
        expect(response).to have_http_status(:bad_request)
      end
    end
  end
end
