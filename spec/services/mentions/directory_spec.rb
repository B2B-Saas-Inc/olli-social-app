# frozen_string_literal: true

require "rails_helper"

RSpec.describe Mentions::Directory do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:directory) { described_class.new(workspace, user) }

  def account(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  it "joins a member's connected profiles into one person to tag" do
    account("linkedin", external_id: "abc123", name: "Jane Smith")
    account("twitter", external_id: "1", name: "Jane", handle: "janes")
    account("bluesky", external_id: "did:plc:jane", name: "jane.bsky.social", handle: "jane.bsky.social")

    entry = directory.suggestions("jan").find { |found| found[:source] == "user" }

    expect(entry).to include(key: "user:#{user.id}", name: "Jane Smith", kind: "person")
    expect(entry[:identities]).to eq(linkedin_urn: "urn:li:person:abc123", linkedin_name: "Jane Smith", twitter_handle: "janes",
                                     bluesky_handle: "jane.bsky.social", bluesky_did: "did:plc:jane")
  end

  it "offers company pages and tracked profiles, and matches on handles" do
    account("linkedin", account_type: "organization", external_id: "42", name: "Acme")
    account("instagram", account_type: "organization", external_id: "9", name: "acme", handle: "acme_ig")
    TrackedProfile.create!(workspace: workspace, added_by: user, profile_type: "vip", display_name: "Victor Vee", linkedin_urn: "xyz789")

    company = directory.suggestions("acme_").sole
    expect(company[:identities]).to include(linkedin_urn: "urn:li:organization:42", instagram_username: "acme_ig")

    victor = directory.suggestions("vee").sole
    expect(victor).to include(source: "tracked_profile", name: "Victor Vee")
    expect(victor[:identities]).to eq(linkedin_urn: "urn:li:person:xyz789", linkedin_name: "Victor Vee")
  end

  it "saves a pick, lists it first next time, and refreshes it from its source" do
    account("bluesky", external_id: "did:plc:jane", name: "jane.bsky.social", handle: "jane.bsky.social")
    twitter = account("twitter", external_id: "1", name: "Jane", handle: "janes")

    first = directory.pick!(key: "user:#{user.id}")
    expect(first).to have_attributes(name: user.full_name, twitter_handle: "janes", created_by: user)

    twitter.update!(status: :inactive)
    again = described_class.new(workspace, user).pick!(key: "user:#{user.id}")
    expect(again.id).to eq(first.id)
    expect(again.twitter_handle).to be_nil

    expect(described_class.new(workspace, user).suggestions("").first).to include(key: "user:#{user.id}", id: first.id)
  end

  it "takes a LinkedIn URN or company link pasted by hand" do
    person = directory.pick!(key: "linkedin", profile: " urn:li:person:Ab_1-2 ", name: "Sam Lee")
    expect(person).to have_attributes(linkedin_urn: "urn:li:person:Ab_1-2", linkedin_name: "Sam Lee", kind: "person")

    company = directory.pick!(key: "linkedin", profile: "https://www.linkedin.com/company/12345/about/", name: "Widgets Inc")
    expect(company).to have_attributes(linkedin_urn: "urn:li:organization:12345", kind: "organization")

    account("linkedin", account_type: "organization", external_id: "77", name: "Acme Corp", handle: "acme-corp")
    page = directory.pick!(key: "linkedin", profile: "linkedin.com/company/acme-corp", name: "")
    expect(page).to have_attributes(linkedin_urn: "urn:li:organization:77", name: "Acme Corp")
  end

  it "asks LinkedIn for a company's page by its vanity name" do
    account("linkedin", external_id: "me", name: "Jane")
    stub_request(:get, "https://api.linkedin.com/rest/organizations")
      .with(query: { q: "vanityName", vanityName: "globex" })
      .to_return(body: { elements: [{ id: 555, localizedName: "Globex" }] }.to_json, headers: { "Content-Type" => "application/json" })

    profile = directory.pick!(key: "linkedin", profile: "https://www.linkedin.com/company/globex")

    expect(profile).to have_attributes(linkedin_urn: "urn:li:organization:555", name: "Globex", linkedin_name: "Globex")
  end

  it "finds a person by profile link or handle among the followers of the workspace's LinkedIn page" do
    account("linkedin", account_type: "organization", external_id: "77", name: "Acme Corp")
    lookup = stub_request(:get, "https://api.linkedin.com/rest/vanityUrl")
             .with(query: { q: "vanityUrlAsOrganization", vanityUrl: "https://www.linkedin.com/in/edwardjwhiteiii",
                            organization: "urn:li:organization:77" })
             .to_return(body: { elements: [{ member: "urn:li:person:Ed123" }] }.to_json,
                        headers: { "Content-Type" => "application/json" })

    from_link = directory.pick!(key: "linkedin", profile: "linkedin.com/in/edwardjwhiteiii/", name: "Edward White")
    from_handle = directory.pick!(key: "linkedin", profile: "@edwardjwhiteiii", name: "Edward White")

    expect([from_link, from_handle]).to all(have_attributes(linkedin_urn: "urn:li:person:Ed123", linkedin_name: "Edward White"))
    expect(lookup).to have_been_requested.twice
  end

  it "explains when LinkedIn does not find the person among the page's followers" do
    account("linkedin", account_type: "organization", external_id: "77", name: "Acme Corp")
    empty = { body: { elements: [] }.to_json, headers: { "Content-Type" => "application/json" } }
    stub_request(:get, "https://api.linkedin.com/rest/vanityUrl").with(query: hash_including({})).to_return(empty)

    expect { directory.pick!(key: "linkedin", profile: "edwardjwhiteiii", name: "Edward White") }
      .to raise_error(described_class::Invalid, /follow one of this workspace's LinkedIn pages/)
  end

  it "reads a person's profile link through a tracked profile with their URN" do
    expect { directory.pick!(key: "linkedin", profile: "https://www.linkedin.com/in/victor-vee", name: "Victor") }
      .to raise_error(described_class::Invalid, /urn:li:person/)

    TrackedProfile.create!(workspace: workspace, added_by: user, profile_type: "vip", display_name: "Victor Vee",
                           linkedin_urn: "urn:li:person:xyz789", profile_url: "https://www.linkedin.com/in/victor-vee/")
    profile = directory.pick!(key: "linkedin", profile: "https://www.linkedin.com/in/victor-vee", name: "")

    expect(profile).to have_attributes(linkedin_urn: "urn:li:person:xyz789", name: "Victor Vee")
  end

  it "refuses what is not LinkedIn and needs a name for a person" do
    expect { directory.pick!(key: "linkedin", profile: "https://example.com/in/x") }.to raise_error(described_class::Invalid)
    expect { directory.pick!(key: "linkedin", profile: "urn:li:person:abc") }.to raise_error(described_class::Invalid, /name/)
  end

  it "takes a Bluesky pick from Bluesky's own record of the DID" do
    body = { did: "did:plc:real", handle: "Real.bsky.social", displayName: "Real Person" }.to_json
    stub_request(:get, "#{Mentions::Bluesky::APPVIEW}/app.bsky.actor.getProfile")
      .with(query: { actor: "did:plc:real" }).to_return(body: body)

    profile = directory.pick!(key: "bluesky:did:plc:real")

    expect(profile).to have_attributes(bluesky_did: "did:plc:real", bluesky_handle: "real.bsky.social", name: "Real Person")
  end

  it "searches Bluesky's public typeahead and survives it being down" do
    actors = [{ did: "did:plc:pat", handle: "pat.bsky.social", displayName: "Pat" },
              { did: "did:plc:bad", handle: "handle.invalid" }]
    stub_request(:get, "#{Mentions::Bluesky::APPVIEW}/app.bsky.actor.searchActorsTypeahead")
      .with(query: { q: "pa", limit: "6" }).to_return(body: { actors: actors }.to_json)

    expect(directory.bluesky("@pa")).to contain_exactly(include(key: "bluesky:did:plc:pat", name: "Pat"))

    stub_request(:get, "#{Mentions::Bluesky::APPVIEW}/app.bsky.actor.searchActorsTypeahead").with(query: { q: "zz", limit: "6" }).to_timeout
    expect(directory.bluesky("zz")).to eq([])
  end

  it "never calls X to find people" do
    account("twitter", external_id: "1", handle: "janes")

    directory.suggestions("j")

    expect(a_request(:any, /x\.com|twitter\.com/)).not_to have_been_made
  end
end
