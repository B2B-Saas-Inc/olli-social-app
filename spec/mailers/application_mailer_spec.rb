# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationMailer do
  mailers = Rails.root.glob("app/mailers/*.rb").map { |path| path.basename(".rb").to_s.camelize.constantize }

  # A mailer action without templates only fails once its delivery job runs.
  describe "templates" do
    (mailers - [described_class]).each do |mailer|
      mailer.action_methods.sort.each do |action|
        it "exist in HTML and text for #{mailer}##{action}" do
          formats = mailer.new.lookup_context.find_all(action, [mailer.mailer_name]).map(&:format)

          expect(formats).to include(:html, :text)
        end
      end
    end
  end

  describe "addressing" do
    def with_env(overrides)
      stub_const("ENV", ENV.to_h.except("EMAIL_FROM", "RESEND_FROM_EMAIL", "SUPPORT_EMAIL", "ADMIN_EMAIL").merge(overrides))
    end

    let(:user) { create(:user) }
    let(:inquiry) { { name: "A", company: "B", email: "lead@example.com", user_count: 5, message: "Hi" } }
    # One message from each mailer that once set its own sender.
    let(:messages) do
      notification = Notification.new(title: "Heads up", body: "Something happened")
      post = AmplificationPost.new(platform: "linkedin", post_url: "https://www.linkedin.com/posts/example")
      [
        AuthMailer.reset_password_instructions(user, "abc123"),
        NotificationMailer.general_notification(user, notification),
        AmplificationMailer.submission_confirmation(user, post, create(:workspace)),
        AdminMailer.contact_sales_inquiry(**inquiry)
      ]
    end

    def senders
      messages.map { |message| message.from.first }.uniq
    end

    describe "sender" do
      it "is EMAIL_FROM" do
        with_env("EMAIL_FROM" => "hello@tx.example.com", "RESEND_FROM_EMAIL" => "old@tx.example.com")

        expect(senders).to eq(["hello@tx.example.com"])
      end

      it "falls back to the old variable name while EMAIL_FROM is unset or blank" do
        with_env("EMAIL_FROM" => "", "RESEND_FROM_EMAIL" => "old@tx.example.com")

        expect(senders).to eq(["old@tx.example.com"])
      end

      it "defaults to the verified PostHog sender" do
        with_env({})

        expect(senders).to eq(["no-reply@tx.ollisocial.com"])
      end
    end

    describe "sales inquiries" do
      def recipient
        AdminMailer.contact_sales_inquiry(**inquiry).to
      end

      it "go to the support inbox address" do
        with_env("SUPPORT_EMAIL" => "support@inbox.example.com", "ADMIN_EMAIL" => "boss@example.com")

        expect(recipient).to eq(["support@inbox.example.com"])
      end

      it "go to ADMIN_EMAIL until the support inbox address is set" do
        with_env("SUPPORT_EMAIL" => "", "ADMIN_EMAIL" => "boss@example.com")

        expect(recipient).to eq(["boss@example.com"])
      end

      it "keep the old default when neither is set" do
        with_env({})

        expect(recipient).to eq(["admin@ollisocial.com"])
      end
    end
  end
end
