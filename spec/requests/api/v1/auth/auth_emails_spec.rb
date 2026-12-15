# frozen_string_literal: true

require "rails_helper"

# Every request here makes Devise call AuthMailer, which it does with
# (record, token, opts).
RSpec.describe "Devise auth emails", type: :request do
  include ActiveJob::TestHelper

  let(:deliveries) { ActionMailer::Base.deliveries }

  before { deliveries.clear }

  # Saved without sending the on-create email, so each example exercises
  # only the endpoint under test.
  def unconfirmed_user
    build(:user, confirmed_at: nil).tap do |user|
      user.skip_confirmation_notification!
      user.save!
    end
  end

  def token_from(mail)
    mail.text_part.decoded[/token=([\w-]+)/, 1]
  end

  def sign_in_status(email, password)
    post "/v1/auth/sign_in", params: { user: { email: email, password: password } }, as: :json
    response.status
  end

  def resend_confirmation(email)
    post "/v1/auth/confirmation", params: { user: { email: email } }, as: :json
  end

  describe "POST /v1/auth/sign_up" do
    let(:params) do
      { user: { email: "new@example.com", password: "password123!", password_confirmation: "password123!" } }
    end

    it "creates the account and emails a working confirmation token" do
      post "/v1/auth/sign_up", params: params, as: :json

      expect(response).to have_http_status(:created)
      expect(deliveries.map(&:to)).to eq([["new@example.com"]])

      token = token_from(deliveries.last)
      expect(sign_in_status("new@example.com", "password123!")).to eq(401)

      get "/v1/auth/confirmation", params: { confirmation_token: token }
      expect(User.find_by!(email: "new@example.com")).to be_confirmed
      expect(sign_in_status("new@example.com", "password123!")).to eq(200)
    end
  end

  # The web app calls this with XHR, which would follow a redirect and report
  # its result instead of the confirmation's.
  describe "GET /v1/auth/confirmation" do
    let(:user) { unconfirmed_user }
    let(:json) { { "Accept" => "application/json" } }

    it "confirms the account and answers with JSON, not a redirect" do
      get "/v1/auth/confirmation", params: { confirmation_token: user.confirmation_token }, headers: json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("message" => "Email confirmed.")
      expect(user.reload).to be_confirmed
    end

    it "rejects an unknown token" do
      get "/v1/auth/confirmation", params: { confirmation_token: "unknown" }, headers: json

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  # src/api/auth.ts matches this exact message to offer a new confirmation email.
  describe "POST /v1/auth/sign_in before confirming" do
    let(:user) { unconfirmed_user }

    it "says to confirm the address when the password is right" do
      expect(sign_in_status(user.email, "password123!")).to eq(401)
      expect(response.parsed_body).to eq("error" => "You have to confirm your email address before continuing.")
    end

    it "does not reveal an unconfirmed account to a wrong password" do
      expect(sign_in_status(user.email, "wrong-password")).to eq(401)
      expect(response.parsed_body).to eq("error" => "Invalid email or password.")
    end
  end

  # Neither endpoint may reveal whether an address is registered: every
  # well-formed address gets the same answer, and the request itself neither
  # looks the account up nor sends anything.
  shared_examples "an endpoint that hides which addresses are registered" do
    def answer_for(email)
      request_email(email)
      [response.status, response.parsed_body]
    end

    def user_queries(&)
      queries = []
      record = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?('FROM "users"') }
      ActiveSupport::Notifications.subscribed(record, "sql.active_record", &)
      queries
    end

    let(:addresses) { [recipient.email, other_address, "nobody@example.com"] }

    it "answers every address alike" do
      answers = addresses.map { |email| answer_for(email) }

      expect(answers.uniq).to eq([[200, { "message" => success_message }]])
    end

    it "does the same work for every address: one job, no lookup, no send" do
      addresses.each do |email|
        clear_enqueued_jobs

        expect(user_queries { request_email(email) }).to be_empty, email
        expect(enqueued_jobs.map { |job| job["job_class"] }).to eq(["AccountEmailJob"]), email
      end
      expect(deliveries).to be_empty
    end

    it "emails only the address that has something to receive" do
      addresses.each { |email| request_email(email) }
      perform_enqueued_jobs

      expect(deliveries.map(&:to)).to eq([[recipient.email]])
      expect(deliveries.last.subject).to eq(subject_line)
    end

    it "matches the address regardless of case and surrounding spaces" do
      request_email("  #{recipient.email.upcase} ")
      perform_enqueued_jobs

      expect(deliveries.map(&:to)).to eq([[recipient.email]])
    end

    it "answers as usual when the send fails, and queues another attempt" do
      allow(AuthMailer).to receive(mailer_action).and_raise(Net::ReadTimeout)

      expect(answer_for(recipient.email)).to eq([200, { "message" => success_message }])
      perform_enqueued_jobs
      expect(enqueued_jobs.map { |job| [job["job_class"], job["executions"]] }).to eq([["AccountEmailJob", 1]])
    end

    # Rejected on the text alone, so this says nothing about any account.
    ["", "   ", "not-an-address", "#{"a" * 250}@example.com", ["a@example.com"], nil].each do |input|
      it "rejects #{input.inspect.truncate(30)} without queuing anything" do
        request_email(input)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body.dig("error", "details")).to eq(["Enter a valid email address"])
        expect(enqueued_jobs).to be_empty
      end
    end

    it "rejects a request without a user object" do
      post path, params: { user: "a@example.com" }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(enqueued_jobs).to be_empty
    end
  end

  describe "POST /v1/auth/confirmation" do
    let(:path) { "/v1/auth/confirmation" }
    let!(:recipient) { unconfirmed_user }
    let(:other_address) { create(:user).email } # already confirmed
    let(:mailer_action) { :confirmation_instructions }
    let(:success_message) { "If this address is waiting for confirmation, we sent it a new link." }
    let(:subject_line) { "Confirm your Olli Social account" }

    before { deliveries.clear }

    def request_email(email)
      resend_confirmation(email)
    end

    it_behaves_like "an endpoint that hides which addresses are registered"

    it "emails a working confirmation token" do
      resend_confirmation(recipient.email)
      perform_enqueued_jobs

      get "/v1/auth/confirmation", params: { confirmation_token: token_from(deliveries.last) }
      expect(recipient.reload).to be_confirmed
    end

    it "resends a pending change of address to the new address" do
      changing = create(:user)
      changing.update!(email: "moved@example.com")
      deliveries.clear
      clear_enqueued_jobs

      resend_confirmation("moved@example.com")
      perform_enqueued_jobs

      expect(deliveries.map(&:to)).to eq([["moved@example.com"]])
    end
  end

  describe "POST /v1/auth/password" do
    let(:path) { "/v1/auth/password" }
    let!(:recipient) { create(:user) }
    let(:other_address) { "someone-else@example.com" }
    let(:mailer_action) { :reset_password_instructions }
    let(:success_message) { "If an account exists for this address, we sent password reset instructions." }
    let(:subject_line) { "Reset your Olli Social password" }
    let(:new_password) { { password: "changed456!", password_confirmation: "changed456!" } }

    before { deliveries.clear }

    def request_email(email)
      post "/v1/auth/password", params: { user: { email: email } }, as: :json
    end

    it_behaves_like "an endpoint that hides which addresses are registered"

    it "emails a working reset token" do
      request_email(recipient.email)
      perform_enqueued_jobs

      reset = new_password.merge(reset_password_token: token_from(deliveries.last))
      put "/v1/auth/password", params: { user: reset }, as: :json
      expect(recipient.reload.valid_password?("changed456!")).to be true
    end
  end

  describe "superadmin actions" do
    let(:admin) { create(:user, :superadmin) }
    let(:user) { create(:user, email: "old@example.com") }

    it "emails reset instructions to the user" do
      post "/v1/admin/users/#{user.id}/reset_password", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:ok)
      expect(deliveries.map(&:to)).to eq([["old@example.com"]])
      expect(deliveries.last.subject).to eq("Reset your Olli Social password")
    end

    it "sends reconfirmation to the new address, not the current one" do
      patch "/v1/admin/users/#{user.id}",
            params: { user: { email: "new@example.com" } },
            headers: auth_headers_for(admin), as: :json

      expect(response).to have_http_status(:ok)
      expect(deliveries.map(&:to)).to eq([["new@example.com"]])
      expect(user.reload).to have_attributes(email: "old@example.com", unconfirmed_email: "new@example.com")
    end
  end
end
