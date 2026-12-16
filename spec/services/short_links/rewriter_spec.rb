# frozen_string_literal: true

require "rails_helper"

RSpec.describe ShortLinks::Rewriter, :short_links do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:account) { create(:social_account, workspace: workspace, user: user, platform_name: "linkedin") }

  def event(**attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account, **attributes)
  end

  it "shortens each link once, tagged for the post's network" do
    post = event(content: "New: https://example.com/a and again https://example.com/a. Local http://localhost/x")

    result = described_class.new(post).call

    link = ShortLink.sole
    expect(result.content).to eq("New: #{link.url} and again #{link.url}. Local http://localhost/x")
    expect(link).to have_attributes(host: "olli.link", network: "linkedin", calendar_event_id: post.id,
                                    destination_url: "https://example.com/a")
    expect(link.code).to match(/\A[A-Za-z0-9]{7}\z/)
    expect(link.target_url).to include("utm_source=linkedin", "utm_medium=organic", "utm_content=#{post.id}", "utm_id=#{link.id}")
  end

  it "shortens an Instagram caption's links too, though they don't link there", :aggregate_failures do
    instagram = create(:social_account, workspace: workspace, user: user, platform_name: "instagram")
    post = build(:calendar_event, workspace: workspace, user: user, social_account: instagram, content: "https://example.com/a")
    post.save!(validate: false)

    result = described_class.new(post).call

    expect(result.content).to eq(ShortLink.sole.url)
    expect(ShortLink.sole).to have_attributes(network: "instagram", destination_url: "https://example.com/a")
  end

  it "gives each link its own utm_id" do
    described_class.new(event(content: "https://example.com/a https://example.com/b")).call

    ids = ShortLink.all.map { |link| Rack::Utils.parse_query(URI.parse(link.target_url).query)["utm_id"] }
    expect(ids).to match_array(ShortLink.pluck(:id))
  end

  it "uses the post's own UTM values over the workspace's" do
    post = event(content: "https://example.com/a?utm_medium=email",
                 link_settings: { "utm" => { "utm_medium" => { "value" => "paid-social", "override" => true },
                                             "utm_term" => { "value" => "{network}", "override" => false } } })

    described_class.new(post).call

    expect(Rack::Utils.parse_query(URI.parse(ShortLink.sole.target_url).query))
      .to include("utm_medium" => "paid-social", "utm_term" => "linkedin", "utm_source" => "linkedin")
  end

  it "refuses a post whose own UTM values use unknown fields" do
    post = build(:calendar_event, workspace: workspace, user: user, social_account: account, content: "x",
                                  link_settings: { "utm" => { "utm_term" => { "value" => "{secret}" } } })

    expect(post).not_to be_valid
    expect(post.errors[:link_settings]).to include("utm_term uses unknown fields: secret")
  end

  it "reuses the post's links when it is sent again" do
    post = event(content: "https://example.com/a")

    first = described_class.new(post).call.content
    second = described_class.new(post.reload).call.content

    expect([second, ShortLink.count]).to eq([first, 1])
  end

  it "shortens links in X replies too" do
    x = create(:social_account, workspace: workspace, user: user, platform_name: "twitter")
    allow(Social::XAccess).to receive(:allowed?).and_return(true)
    post = event(social_account: x, content: "Thread", thread_replies: ["More at https://example.com/r"])

    result = described_class.new(post).call

    expect(result.replies.first).to match(%r{\AMore at https://olli\.link/[A-Za-z0-9]{7}\z})
    expect(ShortLink.sole.network).to eq("x")
  end

  it "changes nothing when the post turns shortening off" do
    post = event(content: "https://example.com/a", link_settings: { "shorten" => false })

    expect(described_class.new(post).call.content).to eq("https://example.com/a")
    expect(ShortLink.count).to eq(0)
  end

  it "refuses a link Google Web Risk lists as unsafe" do
    post = event(content: "https://bad.example.com/x")
    allow(ShortLinks::WebRisk).to receive(:unsafe).and_return(["https://bad.example.com/x"])

    expect { described_class.new(post).call }.to raise_error(described_class::UnsafeLinkError, /bad\.example\.com/)
    expect(ShortLink.count).to eq(0)
  end
end
