# frozen_string_literal: true

require "rails_helper"

RSpec.describe Mentions::Renderer, :without_signoff do
  let(:workspace) { create(:workspace) }
  let(:jane) do
    create(:mention_profile, workspace: workspace, name: "Jane Smith", linkedin_urn: "urn:li:person:abc123", linkedin_name: "Jane Smith",
                             twitter_handle: "janes", bluesky_handle: "jane.bsky.social", bluesky_did: "did:plc:jane",
                             threads_username: "jane.threads", instagram_username: "jane_ig")
  end
  let(:acme) do
    create(:mention_profile, workspace: workspace, name: "Acme (Group)", kind: "organization", linkedin_urn: "urn:li:organization:42")
  end

  def token(profile, name = profile.name)
    "@[#{name.gsub(/[\\\]]/) { |c| "\\#{c}" }}](mention:#{profile.id})"
  end

  def render(text, platform)
    described_class.new(workspace, text).text(platform)
  end

  it "writes each network's own tag, and the plain name where there is none", :aggregate_failures do
    text = "Thanks #{token(jane)}!"

    expect(render(text, "twitter")).to eq("Thanks @janes!")
    expect(render(text, "threads")).to eq("Thanks @jane.threads!")
    expect(render(text, "instagram")).to eq("Thanks @jane_ig!")
    expect(render(text, "bluesky")).to eq("Thanks @jane.bsky.social!")
    expect(render(text, "linkedin")).to eq("Thanks Jane Smith!")
    expect(render(text, "facebook")).to eq("Thanks Jane Smith!")
    expect(render(text, "youtube")).to eq("Thanks Jane Smith!")
  end

  it "falls back to the name for someone with no identity on the network and lists them" do
    renderer = described_class.new(workspace, "Hi #{token(acme)} and #{token(jane)}")

    expect(renderer.text("twitter")).to eq("Hi Acme (Group) and @janes")
    expect(renderer.untagged("twitter")).to eq(["Acme (Group)"])
    expect(renderer.untagged("linkedin")).to be_empty
  end

  it "builds LinkedIn little text with the rest escaped and the tags left unescaped" do
    text = "Meet #{token(jane)} at #{token(acme)} (today) #launch @someone"

    expect(described_class.new(workspace, text).linkedin_commentary)
      .to eq("Meet @[Jane Smith](urn:li:person:abc123) at @[Acme \\(Group\\)](urn:li:organization:42) \\(today\\) #launch \\@someone")
  end

  it "uses the name LinkedIn knows in the tag" do
    jane.update!(linkedin_name: "Jane")

    expect(described_class.new(workspace, token(jane)).linkedin_commentary).to eq("@[Jane](urn:li:person:abc123)")
  end

  it "adds a Bluesky mention facet over the UTF-8 bytes of the handle" do
    result = described_class.new(workspace, "🌱 é #{token(jane)} ok").bluesky

    expect(result[:text]).to eq("🌱 é @jane.bsky.social ok")
    start = "🌱 é ".bytesize
    expect(result[:facets]).to eq([{ index: { byteStart: start, byteEnd: start + "@jane.bsky.social".bytesize },
                                     features: [{ "$type" => "app.bsky.richtext.facet#mention", did: "did:plc:jane" }] }])
  end

  it "never uses another workspace's profile, and keeps the token's name instead" do
    other = create(:mention_profile, twitter_handle: "elsewhere")

    expect(render("Hi #{token(other, "Someone")}", "twitter")).to eq("Hi Someone")
  end

  it "shows tokens as names for previews, with escaped brackets undone" do
    expect(described_class.display("A #{token(jane, "J [x]")} B")).to eq("A J [x] B")
    expect(described_class.ids("#{token(jane)} #{token(jane)}")).to eq([jane.id])
  end

  it "counts the rendered text against the network's limit, not the token" do
    text = "#{token(jane)} #{"x" * 260}"
    expect(text.length).to be > 280

    expect(Social::PostRules.errors("twitter", text, nil, workspace: workspace)).to be_empty
    expect(Social::PostRules.errors("twitter", text, nil, replies: ["#{token(jane)} #{"y" * 270}"], workspace: workspace)).to be_empty
    expect(Social::PostRules.errors("twitter", "#{text}#{"z" * 20}", nil, workspace: workspace).join).to include("this post has 287")
  end
end
