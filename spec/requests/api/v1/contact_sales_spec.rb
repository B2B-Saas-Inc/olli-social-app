# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::ContactSales", type: :request do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  # What the web form posts: every field is a string, only name and email are required.
  let(:inquiry) do
    { name: "Ada Lovelace", company: "Analytical Engines", email: "ada@example.com", user_count: "25", message: "Tell us more." }
  end

  before { ActionMailer::Base.deliveries.clear }

  def submit(params = inquiry, headers: {}, path: "/v1/contact_sales")
    post path, params: params, headers: headers, as: :json
  end

  def delivered
    perform_enqueued_jobs
    ActionMailer::Base.deliveries
  end

  describe "POST /v1/contact_sales without signing in" do
    it "emails the inquiry to the admin inbox with the visitor as reply-to" do
      submit

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["message"]).to eq("Thanks! We will be in touch shortly.")
      expect(delivered.map(&:to)).to eq([["admin@ollisocial.com"]])
      expect(delivered.first.reply_to).to eq(["ada@example.com"])
      expect(delivered.first.text_part.decoded).to include("Ada Lovelace", "Analytical Engines", "25", "Tell us more.")
    end

    it "needs only a name and an email" do
      submit(inquiry.merge(company: "", user_count: "", message: ""))

      expect(response).to have_http_status(:ok)
      expect(delivered.size).to eq(1)
    end

    it "accepts a numeric user count and ignores surrounding whitespace" do
      submit(inquiry.merge(name: "  Ada Lovelace ", email: " ada@example.com ", user_count: 25))

      expect(response).to have_http_status(:ok)
      expect(delivered.first.reply_to).to eq(["ada@example.com"])
      expect(delivered.first.subject).to eq("New Contact Sales Inquiry from Ada Lovelace (Analytical Engines)")
    end

    it "keeps line breaks in the message" do
      submit(inquiry.merge(message: "First line\nSecond line"))

      expect(response).to have_http_status(:ok)
      expect(delivered.size).to eq(1)
    end

    it "ignores a workspace parameter" do
      submit(inquiry.merge(workspace_id: "someone-elses-workspace"))

      expect(response).to have_http_status(:ok)
    end

    it "treats an unusable token or API key as an anonymous visitor" do
      submit(headers: { "Authorization" => "Bearer not-a-jwt" })
      expect(response).to have_http_status(:ok)

      submit(headers: { "X-API-Key" => "olli_sk_unknown" })
      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /v1/contact_sales when signed in" do
    it "sends the inquiry" do
      submit(headers: auth_headers_for(create(:user)))

      expect(response).to have_http_status(:ok)
      expect(delivered.size).to eq(1)
    end

    it "refuses a suspended account" do
      user = create(:user)
      headers = auth_headers_for(user)
      user.update_column(:disabled_at, Time.current)

      submit(headers: headers)

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body.dig("error", "code")).to eq("account_suspended")
      expect(delivered).to be_empty
    end
  end

  describe "input validation" do
    shared_examples "a rejected inquiry" do |field, changes|
      it "rejects it, naming #{field}, and sends nothing" do
        submit(inquiry.merge(changes))

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body.dig("error", "code")).to eq("VALIDATION_ERROR")
        expect(response.parsed_body.dig("error", "details").keys).to eq([field.to_s])
        expect(enqueued_jobs).to be_empty
      end
    end

    context "without a name" do
      it_behaves_like "a rejected inquiry", :name, { name: "   " }
    end

    context "without an email" do
      it_behaves_like "a rejected inquiry", :email, { email: "" }
    end

    context "with something that is not an email address" do
      it_behaves_like "a rejected inquiry", :email, { email: "not-an-address" }
    end

    context "with two addresses in the email field" do
      it_behaves_like "a rejected inquiry", :email, { email: "ada@example.com, victim@example.org" }
    end

    context "with a header smuggled after the email address" do
      it_behaves_like "a rejected inquiry", :email, { email: "ada@example.com\r\nBcc: victim@example.org" }
    end

    context "with a list instead of an email address" do
      it_behaves_like "a rejected inquiry", :email, { email: ["ada@example.com", "victim@example.org"] }
    end

    context "with an overlong email address" do
      it_behaves_like "a rejected inquiry", :email, { email: "#{"a" * 250}@example.com" }
    end

    context "with a line break in the name" do
      it_behaves_like "a rejected inquiry", :name, { name: "Ada\nLovelace" }
    end

    context "with an overlong name" do
      it_behaves_like "a rejected inquiry", :name, { name: "a" * 101 }
    end

    context "with a line break in the company" do
      it_behaves_like "a rejected inquiry", :company, { company: "Analytical\r\nEngines" }
    end

    context "with an overlong company" do
      it_behaves_like "a rejected inquiry", :company, { company: "a" * 151 }
    end

    context "with a user count that is not a whole number" do
      it_behaves_like "a rejected inquiry", :user_count, { user_count: "lots" }
    end

    context "with a negative user count" do
      it_behaves_like "a rejected inquiry", :user_count, { user_count: "-3" }
    end

    context "with an overlong message" do
      it_behaves_like "a rejected inquiry", :message, { message: "a" * 5001 }
    end

    it "says what is wrong in words the form can show" do
      submit(inquiry.merge(email: "not-an-address"))

      expect(response.parsed_body.dig("error", "message")).to eq("Email is invalid")
    end
  end

  describe "rate limiting" do
    around do |example|
      original = Rack::Attack.cache.store
      Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
      freeze_time { example.run }
    ensure
      Rack::Attack.cache.store = original
    end

    # Behind Fly the last X-Forwarded-For entry is the app's own address, the
    # same for every visitor; Fly-Client-IP is the visitor.
    def visitor(ip)
      { "Fly-Client-IP" => ip, "X-Forwarded-For" => "#{ip}, 198.51.100.1" }
    end

    it "allows five inquiries an hour from one visitor" do
      5.times { submit(headers: visitor("203.0.113.7")) }
      expect(response).to have_http_status(:ok)

      submit(headers: visitor("203.0.113.7"))

      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to eq("3600")
      expect(enqueued_jobs.size).to eq(5)
    end

    it "does not let one visitor use up another's allowance" do
      6.times { submit(headers: visitor("203.0.113.7")) }

      submit(headers: visitor("203.0.113.8"))

      expect(response).to have_http_status(:ok)
    end

    it "counts every spelling of the path the router accepts" do
      5.times { submit(headers: visitor("203.0.113.7")) }

      ["/v1/contact_sales.json", "/v1/contact_sales/", "//v1//contact_sales", "/v1/contact_sales.anything"].each do |path|
        submit(headers: visitor("203.0.113.7"), path: path)

        expect(response).to have_http_status(:too_many_requests), path
      end
    end

    it "falls back to the connecting address away from Fly" do
      6.times { submit(headers: { "REMOTE_ADDR" => "203.0.113.9" }) }

      expect(response).to have_http_status(:too_many_requests)
    end

    it "lets the visitor try again after an hour" do
      6.times { submit(headers: visitor("203.0.113.7")) }
      travel 1.hour

      submit(headers: visitor("203.0.113.7"))

      expect(response).to have_http_status(:ok)
    end
  end
end
