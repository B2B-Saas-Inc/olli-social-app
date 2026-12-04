# frozen_string_literal: true

require "rails_helper"

# What request.remote_ip is worth to everything that is not a throttle. Rate
# limits have their own examples in rate_limiting_spec.rb.
RSpec.describe "Visitor address", type: :request do
  include ActiveJob::TestHelper

  # What production sees: Fly Proxy connects from a private address, ends
  # X-Forwarded-For with the app's own public address, which every visitor
  # shares, and puts the visitor's in Fly-Client-IP.
  let(:app_address) { "198.51.100.1" }
  let(:visitor_address) { "203.0.113.7" }

  def behind_fly(ip = visitor_address, forwarded_for: "#{ip}, #{app_address}")
    { "REMOTE_ADDR" => "172.19.1.217", "X-Forwarded-For" => forwarded_for, "Fly-Client-IP" => ip }
  end

  describe "page views from the pixel" do
    def track(headers)
      get "/v1/pixel/px_test/track.gif", params: { url: "https://example.com/" }, headers: headers
    end

    def recorded_address
      enqueued_jobs.last[:args].first.fetch("ip")
    end

    it "records the visitor's network" do
      track(behind_fly)

      expect(response).to have_http_status(:ok)
      expect(recorded_address).to eq("203.0.113.0")
    end

    # The /48 is all that is kept of an IPv6 address. IPv4 written as IPv6 is
    # truncated as the IPv4 address it is, since its /48 is all zeros.
    {
      "2001:db8:1:2:3:4:5:6" => "2001:0db8:0001:0000:0000:0000:0000:0000",
      "2001:db8:ffff:ffff:ffff:ffff:ffff:ffff" => "2001:0db8:ffff:0000:0000:0000:0000:0000",
      "::ffff:203.0.113.7" => "203.0.113.0",
      "::ffff:cb00:7107" => "203.0.113.0"
    }.each do |address, network|
      it "records #{address} as #{network}" do
        track(behind_fly(address))

        expect(response).to have_http_status(:ok)
        expect(recorded_address).to eq(network)
      end
    end

    it "stores it with the page view" do
      workspace = create(:workspace)
      PixelConfig.create!(workspace: workspace, domain: "example.com", pixel_id: "px_test")

      perform_enqueued_jobs { track(behind_fly) }

      expect(PageView.sole.ip_address).to eq("203.0.113.0")
    end

    it "stores only an IPv6 visitor's /48 with the page view" do
      PixelConfig.create!(workspace: create(:workspace), domain: "example.com", pixel_id: "px_test")

      perform_enqueued_jobs { track(behind_fly("2001:db8:1:2:3:4:5:6")) }

      expect(PageView.sole.ip_address).to eq("2001:0db8:0001:0000:0000:0000:0000:0000")
    end

    it "uses the connecting address away from Fly" do
      track({ "REMOTE_ADDR" => "203.0.113.9" })

      expect(recorded_address).to eq("203.0.113.0")
    end

    it "keeps reading X-Forwarded-For away from Fly" do
      track({ "REMOTE_ADDR" => "172.19.1.217", "X-Forwarded-For" => "192.0.2.44" })

      expect(recorded_address).to eq("192.0.2.0")
    end

    it "is not moved by an X-Forwarded-For the visitor sent" do
      track(behind_fly(forwarded_for: "192.0.2.44, #{visitor_address}, #{app_address}"))

      expect(recorded_address).to eq("203.0.113.0")
    end

    it "is not broken by a Client-IP header that disagrees with X-Forwarded-For" do
      track(behind_fly.merge("Client-IP" => "192.0.2.44"))

      expect(response).to have_http_status(:ok)
      expect(recorded_address).to eq("203.0.113.0")
    end

    [
      "", "   ", "unknown", "<script>", "192.0.2.44, 192.0.2.45", "192.0.2.0/24", "fe80::1%anything", "\xFF\xFE".b
    ].each do |value|
      it "ignores a Fly-Client-IP of #{value.inspect}" do
        track(behind_fly.merge("Fly-Client-IP" => value))

        expect(response).to have_http_status(:ok)
        expect(recorded_address).to eq("198.51.100.0")
      end
    end
  end

  describe "the PostHog proxy" do
    let!(:upstream) { stub_request(:post, "https://us.i.posthog.com/e").to_return(status: 200, body: "{}") }

    it "forwards the visitor's address to PostHog" do
      post "/ingest/e/", params: "{}", headers: behind_fly.merge("Content-Type" => "application/json")

      expect(response).to have_http_status(:ok)
      expect(upstream.with(headers: { "X-Forwarded-For" => visitor_address })).to have_been_requested
    end

    it "logs the visitor's address when it blocks a path" do
      allow(Rails.logger).to receive(:warn).and_call_original

      get "/ingest/api/projects", headers: behind_fly

      expect(response).to have_http_status(:forbidden)
      expect(Rails.logger).to have_received(:warn).with(a_string_ending_with("from IP #{visitor_address}"))
    end
  end

  describe "sign-in tracking" do
    let(:user) { create(:user) }

    def sign_in(headers)
      post "/v1/auth/sign_in", params: { user: { email: user.email, password: user.password } }, headers: headers, as: :json
    end

    it "records the visitor's address, and the one before it" do
      sign_in(behind_fly("203.0.113.7"))
      reset! # the next sign-in comes without the first one's session cookie
      sign_in(behind_fly("203.0.113.8"))

      expect(response).to have_http_status(:ok)
      expect(user.reload).to have_attributes(current_sign_in_ip: "203.0.113.8", last_sign_in_ip: "203.0.113.7")
    end

    # devise-jwt authenticates every request afresh, so trackable runs on each.
    it "records it on a request authenticated by token too" do
      get "/v1/profile", headers: auth_headers_for(user).merge(behind_fly)

      expect(response).to have_http_status(:ok)
      expect(user.reload.current_sign_in_ip).to eq(visitor_address)
    end
  end

  describe "the request log" do
    let(:output) { StringIO.new }
    let(:capture) { ActiveSupport::Logger.new(output) }

    around do |example|
      Rails.logger.broadcast_to(capture)
      example.run
    ensure
      Rails.logger.stop_broadcasting_to(capture)
    end

    it "names the visitor" do
      get "/v1/pixel/px_test/track.gif", headers: behind_fly

      expect(output.string).to include(%(Started GET "/v1/pixel/px_test/track.gif" for #{visitor_address} at))
    end
  end
end
