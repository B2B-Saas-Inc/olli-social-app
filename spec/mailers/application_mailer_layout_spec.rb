# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("spec/mailers/previews/transactional_email_preview")

# Every transactional email shares one layout (app/views/layouts/mailer.*), so
# these checks run against all of them at once.
RSpec.describe ApplicationMailer, "#layout" do
  it "previews every action that sends mail" do
    sent = Rails.root.glob("app/mailers/*_mailer.rb").sum do |path|
      path.basename(".rb").to_s.camelize.constantize.action_methods.size
    end
    expect(TransactionalEmailPreview.emails.size).to eq(sent)
  end

  TransactionalEmailPreview.emails.each do |name|
    describe name do
      let(:mail) { TransactionalEmailPreview.call(name) }
      let(:html) { mail.html_part.decoded }
      let(:text) { mail.text_part.decoded }

      it "sends HTML and plain text" do
        expect(mail.html_part).to be_present
        expect(mail.text_part).to be_present
        expect(text).not_to include("<")
      end

      it "uses the shared layout: logo with alt text, a 600px column, light and dark logos" do
        expect(html).to include(%(alt="Olli Social"), "max-width:600px", "olli-social-logo-light.png", "olli-social-logo-dark.png")
        expect(html).to include("prefers-color-scheme: dark")
      end

      it "has one heading and a product footer" do
        expect(html.scan("<h1").size).to eq(1)
        expect(html).to include("Olli Social</strong> &middot; Turn your team into social selling champions.")
        expect(text).to include("--\nOlli Social\nTurn your team into social selling champions.")
      end

      it "carries none of the old template's styling or copy" do
        expect(html).not_to include("#4F46E5", "#4f46e5")
        visible = [html.gsub(/<[^>]+>/, " "), text, mail.subject].join(" ")
        expect(visible).not_to match(/Social Media Management for Teams|\bolli\b(?! Social)/)
      end
    end
  end

  describe "buttons" do
    it "are table-cell links with an Outlook fallback that point where the text part does" do
      mail = TransactionalEmailPreview.call("confirmation_instructions")
      href = mail.html_part.decoded[/<a href="([^"]+)" class="o-btn/, 1]

      expect(href).to eq(mail.text_part.decoded[%r{https?://\S+}])
      expect(mail.html_part.decoded).to include("<v:roundrect", "<w:anchorlock/>")
    end
  end

  describe "user-supplied text" do
    it "is escaped in the HTML" do
      mail = AdminMailer.contact_sales_inquiry(
        name: "<b>Eve</b>", company: "x", email: "eve@example.com", user_count: 1,
        message: "<script>alert(1)</script>\nsecond line"
      )

      expect(mail.html_part.decoded).to include("&lt;script&gt;alert(1)&lt;/script&gt;<br>second line")
      expect(mail.html_part.decoded).not_to include("<script>", "<b>Eve</b>")
    end
  end

  describe "trial_ending without an end date" do
    it "still reads naturally" do
      workspace = create(:workspace)
      mail = BillingMailer.trial_ending(workspace, nil)

      expect(mail.html_part.decoded).to include("Your trial ends soon")
      expect(mail.text_part.decoded).not_to include("ends on")
    end
  end

  describe "network names" do
    it "spell LinkedIn the way the app does, in the subject and body" do
      mail = TransactionalEmailPreview.call("amplification_request")

      expect(mail.subject).to end_with("a post on LinkedIn")
      expect(mail.html_part.decoded).to include(">LinkedIn</p>")
      expect(mail.text_part.decoded).to include("Platform: LinkedIn")
    end
  end
end
