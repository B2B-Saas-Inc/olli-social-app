# frozen_string_literal: true

require "rails_helper"

RSpec.describe ConnectionMailer do
  let(:workspace) { create(:workspace, name: "Acme & Co") }
  let(:member) { member_of(workspace) }
  let(:integration) { linkedin_connection(workspace, user: member) }
  let(:link) { "https://app.test/app/#{workspace.slug}/settings?tab=integrations" }

  before { stub_linkedin_env }

  it "asks the person who connected LinkedIn to reconnect it" do
    mail = described_class.linkedin_reconnect(member, integration)

    expect(mail.to).to eq([member.email])
    expect(mail.subject).to eq("Reconnect LinkedIn to Olli Social")
    expect(mail.text_part.decoded).to include("your connection in Acme & Co", "can't publish", link)
    expect(mail.html_part.decoded).to include("Acme &amp; Co", %(href="#{link}"))
  end

  it "asks an admin to have the owner reconnect it" do
    mail = described_class.linkedin_reconnect(workspace.owner, integration)

    expect(mail.text_part.decoded).to include("#{member.display_name}'s LinkedIn connection", "Ask them to reconnect")
  end
end
