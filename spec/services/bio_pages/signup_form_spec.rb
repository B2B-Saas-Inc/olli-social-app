# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::SignupForm do
  let(:page) { create(:bio_page) }

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    allow(Addrinfo).to receive(:getaddrinfo).with("hooks.example", 443, :INET, :STREAM).and_return([Addrinfo.ip("93.184.216.34")])
  end

  it "is off, and says something sensible, until the owner writes their own", :aggregate_failures do
    form = described_class.new(page)

    expect(form.enabled?).to be(false)
    expect(form.text("heading")).to eq("Stay in the loop")
    expect(form.text("button")).to eq("Subscribe")
    expect(form.webhook_url).to be_nil
  end

  it "keeps what the owner writes, trimmed to its limits", :aggregate_failures do
    settings, problem = described_class.merge(page.settings, enabled: "true", heading: "  Join  us ", message: "x" * 500, button: "Go")
    page.update!(settings: settings)
    form = described_class.new(page.reload)

    expect(problem).to be_nil
    expect(form.enabled?).to be(true)
    expect(form.text("heading")).to eq("Join us")
    expect(form.text("message").length).to eq(300)
    expect(form.text("button")).to eq("Go")
  end

  it "keeps line breaks in the message but not in the other lines", :aggregate_failures do
    settings, = described_class.merge(page.settings, heading: "A\nB", message: "One.\r\n\r\n\r\n\r\nTwo  \t here.\n  Three.", button: "Go\nnow")
    page.update!(settings: settings)
    form = described_class.new(page.reload)

    expect(form.text("message")).to eq("One.\n\nTwo here.\nThree.")
    expect(form.text("heading")).to eq("A B")
    expect(form.text("button")).to eq("Go now")
  end

  it "leaves the settings alone when the webhook address can't be used", :aggregate_failures do
    settings, problem = described_class.merge(page.settings, heading: "New", webhook_url: "http://hooks.example/in")

    expect(settings).to be_nil
    expect(problem).to include("https://")
  end

  it "takes a webhook address, and clears it when blank", :aggregate_failures do
    settings, = described_class.merge(page.settings, webhook_url: "https://hooks.example/in")
    page.update!(settings: settings)
    expect(described_class.new(page.reload).webhook_url).to eq("https://hooks.example/in")

    cleared, = described_class.merge(page.settings, webhook_url: "")
    page.update!(settings: cleared)
    expect(described_class.new(page.reload).webhook_url).to be_nil
  end

  it "has a signing secret that stays the same until it is rotated", :aggregate_failures do
    first = described_class.new(page).secret
    expect(first).to start_with("whsec_")
    expect(described_class.new(page).secret).to eq(first)

    settings, = described_class.merge(page.settings, rotate_secret: true)
    page.update!(settings: settings)
    expect(described_class.new(page.reload).secret).not_to eq(first)
  end

  it "shows the webhook and the count to admins only", :aggregate_failures do
    expect(described_class.new(page).as_json.keys).not_to include(:webhook_url, :webhook_secret, :signups_count)
    expect(described_class.new(page).as_json(admin: true).keys).to include(:webhook_url, :webhook_secret, :signups_count)
  end
end
