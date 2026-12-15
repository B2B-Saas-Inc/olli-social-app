# frozen_string_literal: true

require "rails_helper"

RSpec.describe Mentions::LinkedinTarget do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:target) { described_class.new(workspace, user) }

  def track(urn, url, username = nil)
    workspace.tracked_profiles.create!(added_by: user, profile_type: "vip", display_name: "Alex Lee",
                                       linkedin_urn: urn, profile_url: url, linkedin_username: username)
  end

  it "matches the whole LinkedIn slug, not a prefix, wildcard or another host" do
    track("longer", "https://linkedin.com/in/alex_lee2")
    track("wildcard", "https://linkedin.com/in/alex-lee")
    track("foreign", "https://example.com/in/alex_lee")
    expect { target.resolve("@alex_lee") }.to raise_error(described_class::Unresolved)

    track("right", "https://www.linkedin.com/in/Alex_Lee/?trk=public")
    expect(target.resolve("https://linkedin.com/in/alex_lee").urn).to eq("urn:li:person:right")
  end

  it "refuses a stale username that contradicts the stored profile link" do
    track("stale", "https://linkedin.com/in/different", "alexlee")
    expect { target.resolve("@alexlee") }.to raise_error(described_class::Unresolved)
    expect { target.resolve("@different") }.to raise_error(described_class::Unresolved)
  end

  it "refuses ambiguous identities and malformed slugs" do
    track("first", nil, "alexlee")
    track("second", "https://linkedin.com/in/alexlee")
    expect { target.resolve("@alexlee") }.to raise_error(described_class::Unresolved)
    expect { target.resolve("linkedin.com/in/alex%2Flee") }.to raise_error(described_class::Unresolved)
  end
end
