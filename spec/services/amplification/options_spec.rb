# frozen_string_literal: true

require "rails_helper"

RSpec.describe Amplification::Options do
  let(:workspace) { create(:workspace) }
  let(:author) { member_of(workspace) }
  let(:me) { member_of(workspace) }

  def amplified(platform, id, url)
    AmplificationPost.create!(workspace: workspace, submitted_by: author, platform: platform, original_post_id: id, post_url: url)
  end

  def connect(platform, scopes)
    create(:social_account, workspace: workspace, user: me, platform_name: platform).tap { |a| a.integration.update!(scopes: scopes) }
  end

  def actions(post)
    described_class.new(me, post).call.sole[:actions].to_h { |a| [a[:kind], a[:reason]] }
  end

  it "offers X reposts only on a plan that includes X" do
    connect("twitter", %w[tweet.write])
    post = amplified("twitter", "1800", "https://x.com/a/status/1800")
    allow(Social::XAccess).to receive(:allowed?).and_return(false)
    expect(actions(post)).to eq("repost" => "Your workspace's plan does not include X.")

    allow(Social::XAccess).to receive(:allowed?).and_return(true)
    expect(actions(post)).to eq("repost" => nil)
  end

  it "asks an older Bluesky connection to reconnect for likes and reposts, but can reply" do
    connect("bluesky", [Bluesky::OAuthService::BASE_SCOPE])
    post = amplified("bluesky", "https://bsky.app/profile/a.bsky.social/post/3lbz2xk7q2c2p",
                     "https://bsky.app/profile/a.bsky.social/post/3lbz2xk7q2c2p")

    expect(actions(post)).to eq("repost" => "Reconnect Bluesky in Settings to allow this.",
                                "like" => "Reconnect Bluesky in Settings to allow this.", "comment" => nil)
  end

  it "can only link to a Threads post it did not publish" do
    connect("threads", %w[threads_basic threads_content_publish])
    post = amplified("threads", "C9abc", "https://www.threads.net/@a/post/C9abc")

    expect(actions(post)).to eq("repost" => "Olli can only link to this Threads post.")
    expect(actions(amplified("threads", "17890001", nil))).to eq("repost" => nil)
  end

  it "offers no buttons on Facebook or Instagram, only a self-report" do
    connect("facebook", [])
    option = described_class.new(me, amplified("facebook", "1_2", "https://facebook.com/a/posts/2")).call.sole

    expect(option).to include(actions: [], self_report: true)
  end

  it "ignores accounts that are not personal or not mine" do
    create(:social_account, workspace: workspace, user: me, platform_name: "linkedin", account_type: "organization")
    create(:social_account, workspace: workspace, user: author, platform_name: "linkedin")

    expect(actions(amplified("linkedin", "urn:li:share:1", nil))["repost"]).to match(/Connect your LinkedIn/)
  end
end
