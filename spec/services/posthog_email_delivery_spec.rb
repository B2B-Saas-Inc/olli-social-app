# frozen_string_literal: true

require "rails_helper"

RSpec.describe PosthogEmailDelivery do
  let(:send_url) { "https://us.posthog.com/api/messaging/send/email/" }
  let(:sent) { [] }
  let(:client) do
    PostHog::Client.new(api_key: "phc_test", secret_key: "phs_test", host: "https://us.i.posthog.com",
                        feature_flags_async_load: true, disable_singleton_warning: true, email_request_max_retries: 0)
  end

  around do |example|
    previous = ActionMailer::Base.delivery_method
    ActionMailer::Base.delivery_method = :posthog
    example.run
  ensure
    ActionMailer::Base.delivery_method = previous
  end

  before do
    stub_request(:any, /us\.i\.posthog\.com/).to_return(status: 200, body: "{}")
    stub_request(:post, send_url).to_return do |request|
      sent << { body: JSON.parse(request.body), headers: request.headers }
      { status: 202, body: { message_id: SecureRandom.uuid }.to_json }
    end
    described_class.client = client
  end

  after do
    described_class.client = nil
    client.shutdown
  end

  describe "an auth email" do
    let(:user) { create(:user, display_name: "José") }

    before { AuthMailer.reset_password_instructions(user, "abc123", {}).deliver_now }

    it "sends the rendered content under a template key" do
      expect(sent.first[:body]).to include(
        "to" => user.email, "subject" => "Reset your Olli Social password", "from" => ApplicationMailer.sender_address,
        "template_key" => "auth-reset_password_instructions"
      )
      expect(sent.first[:body].values_at("html", "text")).to all(include("token=abc123", "José"))
    end

    it "marks it sensitive and files it on the user's person" do
      expect(sent.first[:body]).to include("sensitive" => true, "distinct_id" => user.id.to_s)
      expect(sent.first[:headers]).to include("Authorization" => "Bearer phs_test", "Idempotency-Key" => be_present)
    end
  end

  it "keeps the reconfirmation recipient while filing it on the user" do
    user = create(:user)
    AuthMailer.confirmation_instructions(user, "abc123", { to: "new@example.com" }).deliver_now

    expect(sent.first[:body]).to include("to" => "new@example.com", "distinct_id" => user.id.to_s)
  end

  it "sends a resend again, with a new idempotency key" do
    user = create(:user)
    2.times { AuthMailer.reset_password_instructions(user, "abc123").deliver_now }

    expect(sent.map { |request| request[:headers]["Idempotency-Key"] }.uniq.size).to eq(2)
  end

  it "passes reply_to and omits distinct_id for a recipient with no account" do
    AdminMailer.contact_sales_inquiry(name: "A", company: "B", email: "lead@example.com", user_count: 5, message: "Hi").deliver_now

    expect(sent.first[:body]).to include("reply_to" => ["lead@example.com"], "template_key" => "admin-contact_sales_inquiry")
    expect(sent.first[:body]).not_to have_key("distinct_id")
  end

  it "files an invitation on an existing account with that address" do
    invitee = create(:user, email: "invitee@example.com")
    workspace = create(:workspace)
    invitation = workspace.workspace_invitations.create!(email: invitee.email, role: :member, inviter: workspace.owner)

    WorkspaceMailer.invitation(invitation).deliver_now

    expect(sent.first[:body]).to include("template_key" => "workspace-invitation", "distinct_id" => invitee.id.to_s)
  end

  it "raises PostHog's error instead of dropping the email" do
    stub_request(:post, send_url).to_return(status: 422, body: { code: "recipient_suppressed" }.to_json)

    expect { AuthMailer.reset_password_instructions(create(:user), "abc123").deliver_now }
      .to raise_error(PostHog::EmailError) { |error| expect(error.code).to eq("recipient_suppressed") }
  end

  it "refuses a message it cannot send whole" do
    mail = AuthMailer.reset_password_instructions(create(:user), "abc123", { cc: "copy@example.com" })

    expect { mail.deliver_now }.to raise_error(ArgumentError, /one recipient/)
    expect(sent).to be_empty
  end

  it "builds its client for PostHog's own host from the environment" do
    described_class.client = nil
    stub_const("ENV", ENV.to_h.merge("POSTHOG_API_KEY" => "phc_env", "POSTHOG_SECRET_KEY" => "phs_env",
                                     "POSTHOG_HOST" => "https://proxy.example.com"))

    AuthMailer.reset_password_instructions(create(:user), "abc123").deliver_now

    expect(sent.first[:headers]).to include("Authorization" => "Bearer phs_env")
    described_class.client.shutdown
  end
end
