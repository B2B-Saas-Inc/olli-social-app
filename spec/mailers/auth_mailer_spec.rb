# frozen_string_literal: true

require "rails_helper"

RSpec.describe AuthMailer do
  let(:user) { create(:user) }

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
