# frozen_string_literal: true

require "rails_helper"

RSpec.describe AuthMailer do
  let(:user) { create(:user) }

  # Each link must open a page in the web app. Emails already sent carry these
  # paths, so renaming one strands them.
  {
    confirmation_instructions: "/auth/confirm",
    reset_password_instructions: "/auth/reset-password"
  }.each do |notification, path|
    it "links ##{notification} to the web app's #{path} route" do
      mail = described_class.public_send(notification, user, "abc123")
      link = URI(mail.text_part.decoded[%r{https?://\S+}])

      expect([link.path, link.query]).to eq([path, "token=abc123"])
      expect(Rails.root.join("src/App.tsx").read).to include(%(<Route path="#{path}"))
    end
  end

  %i[confirmation_instructions reset_password_instructions].each do |notification|
    describe "##{notification}" do
      it "accepts Devise's (record, token, opts) call" do
        mail = described_class.public_send(notification, user, "abc123", {})

        expect(mail.to).to eq([user.email])
        expect(mail.text_part.decoded).to include("token=abc123")
      end

      it "lets opts override the recipient" do
        mail = described_class.public_send(notification, user, "abc123", { to: "other@example.com" })

        expect(mail.to).to eq(["other@example.com"])
      end

      it "still works without opts" do
        expect(described_class.public_send(notification, user, "abc123").to).to eq([user.email])
      end
    end
  end
end
