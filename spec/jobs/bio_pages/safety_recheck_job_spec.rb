# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::SafetyRecheckJob, :bio_pages, :short_links do
  let(:workspace) { create(:workspace) }
  let(:admin) { create(:user).tap { |user| create(:workspace_membership, user: user, workspace: workspace, role: :admin, status: :active) } }
  let(:page) { create(:bio_page, workspace: workspace) }
  let!(:good) { create(:bio_item, bio_page: page, url: "https://good.example.com/") }
  let!(:bad) { create(:bio_item, bio_page: page, url: "https://bad.example.com/") }

  before do
    admin
    allow(ShortLinks::WebRisk).to receive_messages(configured?: true)
    allow(ShortLinks::WebRisk).to receive(:unsafe) { |urls| urls & ["https://bad.example.com/"] }
  end

  it "turns off a link that Web Risk now lists, with its short link, and tells the admins", :aggregate_failures do
    described_class.perform_now

    expect(bad.reload).to have_attributes(enabled: false, disabled_reason: "web_risk")
    expect(ShortLink.where(bio_item: bad).pluck(:disabled_at)).to all(be_present)
    expect(good.reload.enabled).to be(true)
    expect(ShortLink.where(bio_item: good).pluck(:disabled_at)).to all(be_nil)
    expect(Notification.where(user: admin, notification_type: "bio_link_disabled").count).to eq(1)
  end

  it "does nothing without a Web Risk key" do
    allow(ShortLinks::WebRisk).to receive(:configured?).and_return(false)
    described_class.perform_now

    expect(bad.reload.enabled).to be(true)
  end
end
