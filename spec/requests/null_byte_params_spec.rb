# frozen_string_literal: true

require "rails_helper"

# Postgres cannot take a null byte in text. RejectNullBytes answers for one in
# any parameter; spec/lib/reject_null_bytes_spec.rb covers what it lets through.
RSpec.describe "A null byte in a request parameter", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:refusal) { { "error" => { "code" => "BAD_REQUEST", "message" => "Request contains a null byte." } } }
  let(:user) { create(:user, email: "ada@example.com") }
  let(:workspace) { create(:workspace, owner: user) }

  def expect_refusal
    expect(response).to have_http_status(:bad_request)
    expect(response.parsed_body).to eq(refusal)
  end

  describe "POST /v1/auth/sign_in" do
    before { user }

    def sign_in(email)
      post "/v1/auth/sign_in", params: { user: { email: email, password: "password123!" } }, as: :json
    end

    {
      "a registered email with a null byte inside" => "ada\u0000@example.com",
      "an unregistered email with a null byte inside" => "nobody\u0000@example.com",
      # Ruby's strip removes this one, so it used to sign Ada in.
      "a registered email with a null byte after it" => "ada@example.com\u0000"
    }.each do |description, email|
      it "answers the same, without looking anyone up or hashing, for #{description}" do
        allow(User).to receive(:find_for_database_authentication).and_call_original
        allow(BCrypt::Engine).to receive(:hash_secret).and_call_original

        sign_in(email)

        expect_refusal
        expect(User).not_to have_received(:find_for_database_authentication)
        expect(BCrypt::Engine).not_to have_received(:hash_secret)
        expect(response.headers["Authorization"]).to be_nil
      end
    end

    it "refuses it in a form body" do
      post "/v1/auth/sign_in", params: "user%5Bemail%5D=a%00b&user%5Bpassword%5D=x",
                               headers: { "Content-Type" => "application/x-www-form-urlencoded" }

      expect_refusal
    end

    it "refuses it in the query string" do
      post "/v1/auth/sign_in?user%5Bemail%5D=a%00b&user%5Bpassword%5D=x"

      expect_refusal
    end

    context "with the throttles counting" do
      around do |example|
        original = Rack::Attack.cache.store
        Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
        freeze_time { example.run }
      ensure
        Rack::Attack.cache.store = original
      end

      it "still limits a visitor who sends them" do
        statuses = Array.new(6) do
          sign_in("a\u0000b@example.com")
          response.status
        end

        expect(statuses).to eq([400, 400, 400, 400, 400, 429])
      end
    end
  end

  describe "POST /v1/auth/sign_up" do
    let(:attributes) { { email: "new@example.com", password: "password123!", password_confirmation: "password123!" } }

    { email: "new\u0000@example.com", display_name: "Ada\u0000Lovelace" }.each do |field, value|
      it "refuses it in #{field} and creates no account" do
        expect { post "/v1/auth/sign_up", params: { user: attributes.merge(field => value) }, as: :json }
          .not_to change(User, :count)

        expect_refusal
      end
    end
  end

  describe "other public endpoints" do
    it "queues no password reset email that would fail later" do
      expect { post "/v1/auth/password", params: { user: { email: "a\u0000b@example.com" } }, as: :json }
        .not_to have_enqueued_job

      expect_refusal
    end

    it "refuses it in a confirmation token" do
      get "/v1/auth/confirmation?confirmation_token=%00"

      expect_refusal
    end

    it "refuses it in a path" do
      get "/v1/invitations/%00"

      expect_refusal
    end

    it "queues no page view that would fail later" do
      expect { get "/v1/pixel/abc/track.gif?url=%00" }.not_to have_enqueued_job

      expect_refusal
    end

    it "refuses it in the name of a direct upload" do
      blob = { filename: "a\u0000b.txt", byte_size: 1, checksum: "x", content_type: "text/plain" }

      expect { post "/rails/active_storage/direct_uploads", params: { blob: blob }, as: :json }
        .not_to change(ActiveStorage::Blob, :count)

      expect_refusal
    end

    it "lets the web app read the refusal" do
      post "/v1/auth/sign_in", params: { user: { email: "a\u0000b" } }, headers: { "Origin" => "https://app.ollisocial.com" },
                               as: :json

      expect(response.headers["Access-Control-Allow-Origin"]).to eq("https://app.ollisocial.com")
    end
  end

  describe "signed-in endpoints" do
    it "refuses it in a profile field" do
      expect { patch "/v1/profile", params: { user: { display_name: "a\u0000b" } }, headers: auth_headers_for(user), as: :json }
        .not_to(change { user.reload.display_name })

      expect_refusal
    end

    it "refuses it nested in free-form data stored as JSON" do
      token = user.extension_tokens.create!(workspace: workspace)
      snapshot = { type: "post_impressions", data: { posts: [{ title: "a\u0000b" }] } }

      post "/v1/extension/analytics", params: { snapshots: [snapshot] },
                                      headers: { "X-Olli-Extension-Token" => token.token }, as: :json

      expect_refusal
      expect(ExtensionAnalyticsSnapshot.count).to eq(0)
    end
  end

  describe "file uploads" do
    def upload(filename:, contents:)
      body = [
        "--edge", 'Content-Disposition: form-data; name="asset[name]"', "", "Logo",
        "--edge", 'Content-Disposition: form-data; name="asset[asset_type]"', "", "image",
        "--edge", %(Content-Disposition: form-data; name="asset[file]"; filename="#{filename}"),
        "Content-Type: image/png", "", contents,
        "--edge--", ""
      ].map(&:b).join("\r\n")

      post "/v1/workspaces/#{workspace.slug}/assets",
           params: body, headers: auth_headers_for(user).merge("Content-Type" => "multipart/form-data; boundary=edge")
    end

    it "takes a file whose contents have null bytes" do
      contents = "\x89PNG\r\n\x1A\n\x00\x00\x00\rIHDR\x00".b

      upload(filename: "logo.png", contents: contents)

      expect(response).to have_http_status(:created)
      expect(Asset.last.file.download).to eq(contents)
    end

    it "refuses a null byte in the file's name" do
      expect { upload(filename: "lo%00go.png", contents: "x") }.not_to change(Asset, :count)

      expect_refusal
    end
  end

  describe "signed webhooks, which are answered on the signature over the raw body" do
    def stub_secret(name, *fetch_arguments)
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with(name, *fetch_arguments).and_return("signing-secret")
    end

    def hmac(payload)
      OpenSSL::HMAC.hexdigest("SHA256", "signing-secret", payload)
    end

    it "accepts a signed JSON body with an escaped null byte" do
      stub_secret("ENRICHMENT_WEBHOOK_SECRET", nil)
      pixel = PixelConfig.create!(workspace: workspace, domain: "example.com")
      payload = %({"pixel_id":"#{pixel.pixel_id}","vector_id":"v1","note":"a\\u0000b"})

      expect do
        post "/v1/webhooks/enrichment", params: payload,
                                        headers: { "Content-Type" => "application/json", "X-Webhook-Signature" => hmac(payload) }
      end.to have_enqueued_job(EnrichmentWebhookJob)

      expect(response).to have_http_status(:ok)
    end

    it "accepts a signed form body with an encoded null byte" do
      stub_secret("SLACK_SIGNING_SECRET")
      service = instance_double(Slack::CommandService, handle: { text: "ok" })
      allow(Slack::CommandService).to receive(:new).and_return(service)
      payload = "command=%2Folli&text=help%00"
      timestamp = Time.current.to_i.to_s

      post "/v1/integrations/slack/commands", params: payload, headers: {
        "Content-Type" => "application/x-www-form-urlencoded",
        "X-Slack-Request-Timestamp" => timestamp,
        "X-Slack-Signature" => "v0=#{hmac("v0:#{timestamp}:#{payload}")}"
      }

      expect(response).to have_http_status(:ok)
      expect(service).to have_received(:handle).with(hash_including(text: "help\u0000"))
    end
  end

  describe "the PostHog proxy" do
    {
      "a compressed body" => ["text/plain", "\x1F\x8B\x08\x00\x00\x00".b],
      "a form body" => ["application/x-www-form-urlencoded", "data=a%00b"],
      "a JSON body" => ["application/json", '{"event":"a\u0000b"}']
    }.each do |description, (content_type, body)|
      it "passes #{description} through untouched" do
        upstream = stub_request(:post, "https://us.i.posthog.com/e").with(body: body).to_return(status: 200, body: "{}")

        post "/ingest/e/", params: body, headers: { "Content-Type" => content_type }

        expect(response).to have_http_status(:ok)
        expect(upstream).to have_been_requested
      end
    end
  end
end
