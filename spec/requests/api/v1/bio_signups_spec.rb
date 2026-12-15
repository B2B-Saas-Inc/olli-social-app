# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Link in bio sign-ups API", :bio_pages, :short_links do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/bio_page" }
  let!(:page) { create(:bio_page, workspace: workspace, handle: "acme") }

  def json = response.parsed_body

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    allow(Addrinfo).to receive(:getaddrinfo).with("hooks.example", 443, :INET, :STREAM).and_return([Addrinfo.ip("93.184.216.34")])
  end

  describe "the form's settings" do
    it "are saved with the page, and the webhook is shown to admins only", :aggregate_failures do
      patch base, headers: auth_headers_for(admin), as: :json,
                  params: { form: { enabled: true, heading: "Join", button: "Go", webhook_url: "https://hooks.example/in" } }

      expect(response).to have_http_status(:ok)
      expect(json["data"]["form"]).to include("enabled" => true, "heading" => "Join", "button" => "Go",
                                              "webhook_url" => "https://hooks.example/in", "signups_count" => 0)
      expect(json["data"]["form"]["webhook_secret"]).to start_with("whsec_")

      get base, headers: auth_headers_for(member)
      expect(json["data"]["form"]).to include("enabled" => true, "heading" => "Join")
      expect(json["data"]["form"].keys).not_to include("webhook_url", "webhook_secret", "signups_count")
    end

    it "refuse a webhook address that isn't a public https one, and change nothing", :aggregate_failures do
      patch base, headers: auth_headers_for(admin), as: :json, params: { display_name: "New", form: { enabled: true, webhook_url: "http://hooks.example/in" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "code")).to eq("INVALID_WEBHOOK")
      expect(page.reload.display_name).not_to eq("New")
      expect(page.signup_form.enabled?).to be(false)
    end

    it "can be left alone while something else on the page changes" do
      page.update!(settings: { "form" => { "enabled" => true, "heading" => "Keep" }, "noindex" => false })

      patch base, headers: auth_headers_for(admin), as: :json, params: { noindex: true }

      expect(page.reload.signup_form.text("heading")).to eq("Keep")
    end

    it "rotate the signing secret on request", :aggregate_failures do
      get base, headers: auth_headers_for(admin)
      before_secret = json["data"]["form"]["webhook_secret"]

      patch base, headers: auth_headers_for(admin), as: :json, params: { form: { rotate_secret: true } }

      expect(json["data"]["form"]["webhook_secret"]).not_to eq(before_secret)
    end

    it "can't be changed by a member" do
      patch base, headers: auth_headers_for(member), as: :json, params: { form: { enabled: true } }

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "the list" do
    let!(:older) { create(:bio_signup, bio_page: page, name: "Older", email: "older@example.com", created_at: 2.days.ago) }
    let!(:newer) { create(:bio_signup, bio_page: page, name: "Newer", email: "newer@example.com", created_at: 1.hour.ago) }

    it "shows an admin everyone, newest first", :aggregate_failures do
      get "#{base}/signups", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:ok)
      expect(json["data"].pluck("email")).to eq(%w[newer@example.com older@example.com])
      expect(json["meta"]).to include("total" => 2, "has_more" => false)
    end

    it "pages through a long list" do
      stub_const("Api::V1::BioSignupsController::PER_PAGE", 1)

      get "#{base}/signups", headers: auth_headers_for(admin)
      expect(json["meta"]).to include("has_more" => true)
      expect(json["data"].size).to eq(1)
    end

    it "is closed to members, who would be reading strangers' details", :aggregate_failures do
      get "#{base}/signups", headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)

      get "#{base}/signups/export", headers: auth_headers_for(member)
      expect(response).to have_http_status(:forbidden)
    end

    it "downloads as a CSV a spreadsheet can open safely", :aggregate_failures do
      create(:bio_signup, bio_page: page, name: "=HYPERLINK(\"http://evil\")", email: "x@example.com", created_at: 1.minute.ago)
      create(:bio_signup, bio_page: page, name: "Zoë \"Z\", Jr", email: "z@example.com", created_at: 2.minutes.ago)

      get "#{base}/signups/export", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/csv")
      expect(response.headers["Content-Disposition"]).to include("attachment", "signups-acme-")
      body = response.body
      expect(body).to start_with("﻿\"name\",\"email\",\"signed_up_at\"\r\n")
      expect(body).to include(%("'=HYPERLINK(""http://evil"")","x@example.com"))
      expect(body).to include(%("Zoë ""Z"", Jr","z@example.com"))
      expect(body.lines.size).to eq(5)
    end

    it "lets an admin delete one person", :aggregate_failures do
      delete "#{base}/signups/#{older.id}", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:no_content)
      expect(page.signups.pluck(:id)).to eq([newer.id])
    end

    it "keeps one page's people from another's" do
      other = create(:bio_signup, bio_page: create(:bio_page))

      delete "#{base}/signups/#{other.id}", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:not_found)
      expect(BioSignup.exists?(other.id)).to be(true)
    end
  end

  describe "the webhook" do
    before { page.update!(settings: { "form" => { "enabled" => true, "webhook_url" => "https://hooks.example/in" } }) }

    it "can be tested with a sample, and says what the receiver answered", :aggregate_failures do
      stub_request(:post, "https://hooks.example/in").to_return(status: 200)

      post "#{base}/signups/test_webhook", headers: auth_headers_for(admin)

      expect(json["data"]).to include("ok" => true, "status" => 200)
      expect(WebMock).to(have_requested(:post, "https://hooks.example/in").with { |request| JSON.parse(request.body)["event"] == "bio_page.test" })
      expect(BioSignup.count).to eq(0)
    end

    it "says why a test failed", :aggregate_failures do
      stub_request(:post, "https://hooks.example/in").to_return(status: 500)

      post "#{base}/signups/test_webhook", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "message")).to include("500")
    end

    it "sends a failed sign-up again", :aggregate_failures do
      signup = create(:bio_signup, bio_page: page, webhook_status: "failed", webhook_error: "boom", webhook_attempts: 5)

      expect { post "#{base}/signups/#{signup.id}/resend", headers: auth_headers_for(admin) }.to have_enqueued_job(BioPages::SignupWebhookJob)
      expect(signup.reload).to have_attributes(webhook_status: "pending", webhook_error: nil, webhook_attempts: 0)
    end

    it "can't be tested or resent with no address saved", :aggregate_failures do
      page.update!(settings: { "form" => { "enabled" => true } })
      signup = create(:bio_signup, bio_page: page)

      post "#{base}/signups/test_webhook", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:unprocessable_content)

      post "#{base}/signups/#{signup.id}/resend", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
