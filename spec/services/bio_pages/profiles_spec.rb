# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::Profiles do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace, role: :admin) }

  def account(platform, **attributes)
    create(:social_account, platform_name: platform, workspace: workspace, user: user, **attributes)
  end

  def profile_for(network)
    described_class.new(workspace: workspace, user: user).call.find { |profile| profile[:network] == network }
  end

  it "works out each network's profile address", :aggregate_failures do
    account("twitter", handle: "@acme")
    account("instagram", handle: "acme.co")
    account("threads", handle: "acme.co")
    account("bluesky", handle: "acme.bsky.social")
    account("facebook", external_id: "123456")
    account("youtube", handle: "AcmeTV")

    expect(profile_for("x")[:url]).to eq("https://x.com/acme")
    expect(profile_for("instagram")[:url]).to eq("https://www.instagram.com/acme.co")
    expect(profile_for("threads")[:url]).to eq("https://www.threads.net/@acme.co")
    expect(profile_for("bluesky")[:url]).to eq("https://bsky.app/profile/acme.bsky.social")
    expect(profile_for("facebook")[:url]).to eq("https://www.facebook.com/123456")
    expect(profile_for("youtube")[:url]).to eq("https://www.youtube.com/@AcmeTV")
  end

  it "gives a company page its address, and a personal LinkedIn profile none", :aggregate_failures do
    account("linkedin", account_type: "organization", handle: "acme-co", name: "Acme")
    expect(profile_for("linkedin")[:url]).to eq("https://www.linkedin.com/company/acme-co")

    SocialAccount.destroy_all
    account("linkedin", account_type: "personal")
    expect(profile_for("linkedin")[:url]).to be_nil
  end

  it "leaves out disconnected accounts and other people's personal ones", :aggregate_failures do
    account("instagram", handle: "gone", status: :inactive)
    create(:social_account, platform_name: "twitter", workspace: workspace, user: create(:user), handle: "theirs")

    expect(described_class.new(workspace: workspace, user: user).call).to be_empty
  end

  it "does not put the same profile twice" do
    account("instagram", handle: "acme")
    account("instagram", handle: "acme")

    expect(described_class.new(workspace: workspace, user: user).call.size).to eq(1)
  end
end
