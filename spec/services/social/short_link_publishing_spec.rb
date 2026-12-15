# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Publishing posts with short links", :short_links, :without_signoff, :x_on_plan do # rubocop:disable RSpec/DescribeClass
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:short) { %r{https://olli\.link/[A-Za-z0-9]{7}} }

  def account_for(platform, **attributes)
    create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
  end

  def claimed_event(account, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account, status: :publishing, **attributes)
  end

  it "sends LinkedIn the short link, so the UTM underscores are never escaped" do
    sent = nil
    stub_request(:post, "https://api.linkedin.com/rest/posts").to_return do |request|
      sent = JSON.parse(request.body)["commentary"]
      { status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:9" } }
    end

    event = claimed_event(account_for("linkedin", external_id: "me"), content: "Read https://example.com/guide?utm_source=newsletter")
    Social::Publisher.new(event).call

    link = ShortLink.sole
    expect(sent).to eq("Read #{link.url}")
    expect(link.target_url).to include("utm_source=newsletter", "utm_source_platform=linkedin")
    expect(event.reload).to be_status_published
  end

  it "sends X the same codes in the first post and its replies when retried" do
    posts = []
    stub_request(:post, "https://api.x.com/2/tweets").to_return do |request|
      posts << JSON.parse(request.body)["text"]
      { status: 201, body: { data: { id: posts.size.to_s } }.to_json }
    end

    event = claimed_event(account_for("twitter", handle: "olli"), content: "Out now https://example.com/a",
                                                                  thread_replies: ["Also https://example.com/a and https://example.com/b"])
    Social::Publisher.new(event).call

    expect(posts.first).to match(/\AOut now #{short}\z/)
    expect(ShortLink.count).to eq(2)
    expect(posts.last).to include(ShortLink.find_by(destination_url: "https://example.com/a").url,
                                  ShortLink.find_by(destination_url: "https://example.com/b").url)
  end

  it "counts a long link at its short length, so a post that fits once shortened can go" do
    long = "https://example.com/#{"p" * 400}"
    event = build(:calendar_event, workspace: workspace, user: user, social_account: account_for("threads"),
                                   content: "#{"w" * 400} #{long}")

    expect(event).to be_valid
    event.link_settings = { "shorten" => false }
    expect(event).not_to be_valid
  end

  it "fails the post and names the link when Google lists it as unsafe" do
    allow(ShortLinks::WebRisk).to receive(:unsafe).and_return(["https://bad.example.com/x"])
    event = claimed_event(account_for("linkedin", external_id: "me"), content: "https://bad.example.com/x")

    Social::Publisher.new(event).call

    expect(event.reload).to have_attributes(status: "failed", publish_error: /Web Risk lists bad\.example\.com as unsafe/)
  end

  it "refuses to schedule a post with an unsafe link" do
    allow(ShortLinks::WebRisk).to receive(:unsafe).and_return(["https://bad.example.com/x"])
    account = account_for("linkedin", external_id: "me")

    expect do
      Social::Composer.new(workspace: workspace, user: user)
                      .call(account_ids: [account.id], content: "https://bad.example.com/x", scheduled_for: 1.day.from_now.iso8601)
    end.to raise_error(Social::Composer::Invalid, /unsafe/)
  end

  it "keeps the workspace default the post was made under" do
    account = account_for("linkedin", external_id: "me")
    event = Social::Composer.new(workspace: workspace, user: user)
                            .call(account_ids: [account.id], content: "https://example.com", scheduled_for: 1.day.from_now.iso8601).first

    expect(event.link_settings).to eq("shorten" => true)
  end
end
