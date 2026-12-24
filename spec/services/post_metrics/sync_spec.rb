# frozen_string_literal: true

require "rails_helper"

RSpec.describe PostMetrics::Sync do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:graph) { Meta::OAuthService.graph_url }

  def account_for(platform, scopes: [], **attributes)
    account = create(:social_account, workspace: workspace, user: user, platform_name: platform, **attributes)
    account.integration.update!(scopes: scopes)
    account
  end

  def sync(*platforms, **)
    described_class.new(workspace, platforms: platforms, **).call
  end

  describe "Bluesky" do
    let(:account) { account_for("bluesky", external_id: "did:plc:abc") }

    it "reads public counts for every post in one request, without the account's token" do
      first = published_post(account, "at://did:plc:abc/app.bsky.feed.post/1")
      second = published_post(account, "at://did:plc:abc/app.bsky.feed.post/2")
      request = stub_request(:get, /public\.api\.bsky\.app/)
                .with { |req| URI.decode_www_form(req.uri.query).map(&:first).uniq == ["uris"] }
                .to_return(body: { posts: [
                  { uri: first.external_post_id, likeCount: 5, replyCount: 2, repostCount: 3, quoteCount: 1 },
                  { uri: second.external_post_id, likeCount: 0, replyCount: 0, repostCount: 0, quoteCount: 0 }
                ] }.to_json)

      result = sync("bluesky")

      expect(request).to have_been_requested.once
      expect(result.synced).to eq(2)
      expect(first.reload.post_metrics).to include("likes" => 5, "comments" => 2, "shares" => 4)
      expect(first.post_metrics["synced_at"]).to be_present
      expect(first.post_metrics).not_to have_key("views")
    end

    it "leaves a post read within the hour alone" do
      published_post(account, "at://did:plc:abc/app.bsky.feed.post/1",
                     post_metrics: { "likes" => 1, "synced_at" => 10.minutes.ago.utc.iso8601 })

      expect(sync("bluesky").synced).to eq(0)
      expect(a_request(:get, /public\.api\.bsky\.app/)).not_to have_been_made
    end

    it "skips posts older than the lookback and posts never published" do
      published_post(account, "at://old", scheduled_for: 120.days.ago, published_at: 120.days.ago)
      published_post(account, "at://failed", status: :failed)

      sync("bluesky")

      expect(a_request(:get, /public\.api\.bsky\.app/)).not_to have_been_made
    end
  end

  describe "YouTube" do
    it "reads views, likes and comments from videos.list statistics" do
      account = account_for("youtube")
      account.integration.update!(token_expires_at: 1.hour.from_now)
      video = published_post(account, "vid1")
      stub_request(:get, "#{Youtube::OAuthService::API}/videos")
        .with(query: { part: "statistics", id: "vid1" }, headers: { "Authorization" => "Bearer token-youtube" })
        .to_return(body: { items: [{ id: "vid1", statistics: { viewCount: "120", likeCount: "7", commentCount: "2" } }] }.to_json)

      sync("youtube")

      expect(video.reload.post_metrics).to include("views" => 120, "likes" => 7, "comments" => 2)
    end
  end

  describe "Facebook" do
    it "reads reactions, comments and shares one post at a time with the Page's token, and views only with read_insights" do
      account = account_for("facebook", account_type: "organization", external_id: "page1", access_token: "page-token")
      post = published_post(account, "page1_99")
      request = stub_request(:get, "#{graph}/page1_99")
                .with(query: hash_including("access_token" => "page-token")) { |req| req.uri.query.exclude?("insights") }
                .to_return(body: { reactions: { summary: { total_count: 9 } },
                                   comments: { summary: { total_count: 4 } },
                                   shares: { count: 2 } }.to_json)

      sync("facebook")

      expect(request).to have_been_requested
      expect(post.reload.post_metrics).to include("likes" => 9, "comments" => 4, "shares" => 2)
      expect(post.post_metrics).not_to have_key("views")
    end

    it "never sends the ids parameter, which Graph API v26.0 and later refuse" do
      account = account_for("facebook", account_type: "organization", external_id: "page1", access_token: "page-token")
      first = published_post(account, "page1_1")
      second = published_post(account, "page1_2")
      [["page1_1", 5], ["page1_2", 7]].each do |id, likes|
        stub_request(:get, "#{graph}/#{id}").with(query: hash_including({}))
                                            .to_return(body: { reactions: { summary: { total_count: likes } } }.to_json)
      end

      expect(sync("facebook").synced).to eq(2)
      expect(a_request(:get, /graph\.facebook\.com/).with { |req| req.uri.query.to_s.include?("ids=") }).not_to have_been_made
      expect([first.reload.post_metrics["likes"], second.reload.post_metrics["likes"]]).to eq([5, 7])
    end

    it "adds post_media_view views when read_insights was granted" do
      account = account_for("facebook", scopes: %w[pages_read_engagement read_insights], account_type: "organization",
                                        external_id: "page1", access_token: "page-token")
      post = published_post(account, "page1_99")
      stub_request(:get, "#{graph}/page1_99")
        .with(query: hash_including("fields" => /insights\.metric\(post_media_view\)/))
        .to_return(body: { reactions: { summary: { total_count: 1 } }, comments: { summary: { total_count: 0 } },
                           insights: { data: [{ name: "post_media_view", values: [{ value: 340 }] }] } }.to_json)

      sync("facebook")

      expect(post.reload.post_metrics).to include("views" => 340, "likes" => 1, "shares" => 0)
    end

    describe "by what the stored id names" do
      let(:nonexisting) do
        { status: 400, body: { error: { message: "(#100) Tried accessing nonexisting field (reactions)", code: 100 } }.to_json }
      end
      let(:fetcher) { PostMetrics::Fetchers::Facebook }
      let(:scopes) { [] }
      let(:account) do
        account_for("facebook", scopes: scopes, account_type: "organization", external_id: "page1", access_token: "page-token")
      end
      let(:video) { published_post(account, "777", external_post_url: "https://www.facebook.com/page1/videos/777") }

      # Facebook as documented: only a Page post has reactions.
      def graph_object(id, body)
        stub_request(:get, "#{graph}/#{id}").with(query: hash_including({})).to_return do |request|
          request.uri.query_values["fields"].include?("reactions") ? nonexisting : { body: body.to_json }
        end
      end

      def problem = account.integration.reload.platform_settings.to_h[described_class::PROBLEM]

      it "reads a video's likes and comments without asking for reactions, and leaves its shares unread" do
        request = graph_object(video.external_post_id, likes: { summary: { total_count: 3 } }, comments: { summary: { total_count: 1 } })

        sync("facebook")

        expect(request).to have_been_requested.once
        expect(video.reload.post_metrics).to include("likes" => 3, "comments" => 1)
        expect(video.post_metrics.keys).not_to include("shares", "views")
        expect(problem).to be_nil
      end

      it "reads a photo's likes and says nothing about reconnecting when it has no comments field" do
        photo = published_post(account, "555", external_post_url: "https://www.facebook.com/555")
        stub_request(:get, "#{graph}/555").with(query: hash_including({})).to_return do |request|
          request.uri.query_values["fields"].include?("comments") ? nonexisting : { body: { likes: { summary: { total_count: 6 } } }.to_json }
        end

        sync("facebook")

        expect(photo.reload.post_metrics).to include("likes" => 6)
        expect(photo.post_metrics).not_to have_key("comments")
        expect(problem).to include("failed" => false, "message" => "Facebook did not give the comments count for some posts.")
      end

      it "reads an imported video by its post id, with reactions and shares" do
        imported = published_post(account, "page1_88", external_post_url: "https://www.facebook.com/page1/videos/888/")
        stub_request(:get, "#{graph}/page1_88")
          .with(query: hash_including("fields" => [fetcher::REACTIONS, fetcher::COMMENTS, fetcher::SHARES].join(",")))
          .to_return(body: { reactions: { summary: { total_count: 8 } }, comments: { summary: { total_count: 0 } },
                             shares: { count: 2 } }.to_json)

        sync("facebook")

        expect(imported.reload.post_metrics).to include("likes" => 8, "comments" => 0, "shares" => 2)
      end

      it "keeps asking the other posts for a field one post does not have" do
        odd = published_post(account, "page1_1", published_at: 1.day.ago)
        usual = published_post(account, "page1_2", published_at: 3.days.ago)
        graph_object("page1_1", comments: { summary: { total_count: 4 } })
        stub_request(:get, "#{graph}/page1_2").with(query: hash_including({}))
                                              .to_return(body: { reactions: { summary: { total_count: 5 } } }.to_json)

        sync("facebook")

        expect(odd.reload.post_metrics).to include("comments" => 4)
        expect(odd.post_metrics).not_to have_key("likes")
        expect(usual.reload.post_metrics).to include("likes" => 5)
        expect(problem["message"]).not_to include("Reconnect")
      end

      context "with read_insights" do
        let(:scopes) { %w[read_insights] }

        before { graph_object(video.external_post_id, likes: { summary: { total_count: 3 } }, comments: { summary: { total_count: 1 } }) }

        def insights(**response)
          stub_request(:get, "#{graph}/777/video_insights").with(query: hash_including({})).to_return(**response)
        end

        it "adds a video's views and shares from its insights" do
          insights(body: { data: [{ name: "total_video_views", values: [{ value: 40 }] },
                                  { name: "blue_reels_play_count", values: [{ value: 90 }] },
                                  { name: "post_video_social_actions", values: [{ value: { "COMMENT" => 1, "SHARE" => 2 } }] }] }.to_json)

          sync("facebook")

          expect(video.reload.post_metrics).to include("likes" => 3, "views" => 90, "shares" => 2)
        end

        it "keeps the likes and comments when the insights are refused" do
          insights(status: 400, body: { error: { message: "(#100) Invalid metric", code: 100 } }.to_json)

          sync("facebook")

          expect(video.reload.post_metrics).to include("likes" => 3, "comments" => 1)
          expect(problem["message"]).to eq("Facebook did not give the views count for some posts.")
        end
      end
    end

    it "skips a post Facebook can no longer find and keeps reading the others" do
      account = account_for("facebook", account_type: "organization", external_id: "page1", access_token: "page-token")
      gone = published_post(account, "page1_1")
      kept = published_post(account, "page1_2")
      stub_request(:get, "#{graph}/page1_1").with(query: hash_including({}))
                                            .to_return(status: 400, body: { error: { message: "Object does not exist" } }.to_json)
      stub_request(:get, "#{graph}/page1_2").with(query: hash_including({}))
                                            .to_return(body: { reactions: { summary: { total_count: 2 } } }.to_json)

      result = sync("facebook")

      expect(result.failed).to eq(0)
      expect(kept.reload.post_metrics["likes"]).to eq(2)
      expect(gone.reload.post_metrics).to be_blank
      expect(account.integration.reload.platform_settings.to_h).not_to have_key(described_class::PROBLEM)
    end

    describe "when Facebook refuses part of the request" do
      let(:account) { account_for("facebook", account_type: "organization", external_id: "page1", access_token: "page-token") }
      let(:refusal) { { status: 403, body: { error: { message: "(#10) Requires pages_read_user_content permission", code: 10 } }.to_json } }
      let(:fields) { PostMetrics::Fetchers::Facebook }

      def answer(id, fields, **response)
        stub_request(:get, "#{graph}/#{id}").with(query: hash_including("fields" => fields)).to_return(**response)
      end

      it "keeps the counts it gives, says which one it refused, and stops asking for it" do
        # Posts are read newest first, so page1_100 is read after the refusal.
        post = published_post(account, "page1_99", published_at: 1.day.ago)
        later = published_post(account, "page1_100", published_at: 3.days.ago)
        answer("page1_99", [fields::REACTIONS, fields::COMMENTS, fields::SHARES].join(","), **refusal)
        answer("page1_99", fields::REACTIONS, body: { reactions: { summary: { total_count: 9 } } }.to_json)
        answer("page1_99", fields::COMMENTS, **refusal)
        answer("page1_99", fields::SHARES, body: { shares: { count: 2 } }.to_json)
        answer("page1_100", [fields::REACTIONS, fields::SHARES].join(","),
               body: { reactions: { summary: { total_count: 1 } }, shares: { count: 0 } }.to_json)

        result = sync("facebook")

        expect(result.synced).to eq(2)
        expect(post.reload.post_metrics).to include("likes" => 9, "shares" => 2)
        expect(post.post_metrics).not_to have_key("comments")
        expect(later.reload.post_metrics).to include("likes" => 1)
        problem = account.integration.reload.platform_settings[described_class::PROBLEM]
        expect(problem).to include("failed" => false, "message" => a_string_including("comments count", "pages_read_user_content", "Reconnect"))
      end

      it "fails the read only when every count is refused, and keeps the reason" do
        post = published_post(account, "page1_99")
        stub_request(:get, "#{graph}/page1_99").with(query: hash_including({})).to_return(**refusal)

        expect(sync("facebook").failed).to eq(1)
        expect(post.reload.post_metrics).to be_blank
        expect(account.integration.reload.platform_settings[described_class::PROBLEM])
          .to include("failed" => true, "message" => a_string_including("pages_read_user_content"))
      end

      it "does not retry field by field when the token has expired" do
        published_post(account, "page1_99")
        stub_request(:get, "#{graph}/page1_99").with(query: hash_including({}))
                                               .to_return(status: 401, body: { error: { message: "Session has expired" } }.to_json)

        sync("facebook")

        expect(a_request(:get, "#{graph}/page1_99").with(query: hash_including({}))).to have_been_made.once
      end

      it "forgets the problem after a clean read" do
        post = published_post(account, "page1_99")
        account.integration.update!(platform_settings: { "keep" => 1, described_class::PROBLEM => { "message" => "old" } })
        stub_request(:get, "#{graph}/page1_99").with(query: hash_including({}))
                                               .to_return(body: { reactions: { summary: { total_count: 1 } } }.to_json)

        sync("facebook")

        expect(post.reload.post_metrics["likes"]).to eq(1)
        expect(account.integration.reload.platform_settings).to eq("keep" => 1)
      end
    end
  end

  describe "Instagram" do
    let(:media) { { like_count: 11, comments_count: 3 } }

    it "reads likes and comments one media item at a time without instagram_manage_insights" do
      account = account_for("instagram")
      post = published_post(account, "m1")
      stub_request(:get, "#{graph}/m1").with(query: hash_including("fields" => "like_count,comments_count"))
                                       .to_return(body: media.to_json)

      sync("instagram")

      expect(post.reload.post_metrics).to include("likes" => 11, "comments" => 3)
      expect(post.post_metrics).not_to have_key("views")
      expect(a_request(:get, /graph\.facebook\.com/).with { |req| req.uri.query.to_s.include?("ids=") }).not_to have_been_made
    end

    it "adds views and shares with instagram_manage_insights" do
      account = account_for("instagram", scopes: %w[instagram_basic instagram_manage_insights])
      post = published_post(account, "m1")
      insights = { data: [{ name: "views", values: [{ value: 500 }] }, { name: "shares", values: [{ value: 6 }] }] }
      stub_request(:get, "#{graph}/m1").with(query: hash_including("fields" => /insights\.metric/))
                                       .to_return(body: media.merge(insights: insights).to_json)

      sync("instagram")

      expect(post.reload.post_metrics).to include("likes" => 11, "comments" => 3, "views" => 500, "shares" => 6)
    end

    it "falls back to likes and comments when Instagram refuses an item's insights" do
      account = account_for("instagram", scopes: %w[instagram_manage_insights])
      post = published_post(account, "m1")
      stub_request(:get, "#{graph}/m1").with(query: hash_including("fields" => /insights/))
                                       .to_return(status: 400, body: { error: { message: "Unsupported" } }.to_json)
      stub_request(:get, "#{graph}/m1").with(query: hash_including("fields" => "like_count,comments_count"))
                                       .to_return(body: media.to_json)

      sync("instagram")

      expect(post.reload.post_metrics).to include("likes" => 11)
    end

    it "skips an item it cannot read, and fails only when none can be read" do
      account = account_for("instagram")
      published_post(account, "gone")
      stub_request(:get, "#{graph}/gone").with(query: hash_including({}))
                                         .to_return(status: 400, body: { error: { message: "Object does not exist" } }.to_json)

      expect(sync("instagram").failed).to eq(1)
      expect(account.integration.reload.platform_settings[described_class::PROBLEM])
        .to include("failed" => true, "message" => a_string_including("does not exist"))
    end
  end

  describe "Threads" do
    it "skips a profile connected without threads_manage_insights" do
      account = account_for("threads")
      published_post(account, "t1")

      result = sync("threads")

      expect(result.skipped).to eq(1)
      expect(a_request(:any, /graph\.threads\.com/)).not_to have_been_made
    end

    it "reads insights once the permission is granted" do
      account = account_for("threads", scopes: Threads::OAuthService::SCOPES)
      account.integration.update!(token_expires_at: 30.days.from_now)
      post = published_post(account, "t1")
      data = { views: 90, likes: 8, replies: 2, reposts: 1, quotes: 1, shares: 3 }
             .map { |name, value| { name: name, values: [{ value: value }] } }
      stub_request(:get, "#{Threads::OAuthService::API}/t1/insights")
        .with(query: hash_including("metric" => PostMetrics::Fetchers::Threads::METRICS))
        .to_return(body: { data: data }.to_json)

      sync("threads")

      expect(post.reload.post_metrics).to include("views" => 90, "likes" => 8, "comments" => 2, "shares" => 5)
    end
  end

  describe "X", :x_on_plan do
    it "reads public metrics for up to 100 posts in one call" do
      account = account_for("twitter")
      post = published_post(account, "1001")
      request = stub_request(:get, "https://api.x.com/2/tweets")
                .with(query: { "ids" => "1001", "tweet.fields" => "public_metrics" })
                .to_return(body: { data: [{ id: "1001", public_metrics: { impression_count: 800, like_count: 12, reply_count: 3,
                                                                          retweet_count: 4, quote_count: 1 } }] }.to_json)

      sync("twitter", fresh_for: 0.seconds)

      expect(request).to have_been_requested.once
      expect(post.reload.post_metrics).to include("impressions" => 800, "likes" => 12, "comments" => 3, "shares" => 5)
    end

    it "makes no call for a workspace whose plan leaves X out" do
      allow(Social::XAccess).to receive(:allowed?).and_return(false)
      published_post(account_for("twitter"), "1001")

      expect(sync("twitter").skipped).to eq(1)
      expect(a_request(:any, /api\.x\.com/)).not_to have_been_made
    end
  end

  it "keeps reading other networks when one refuses, and does not report the refusal as a bug" do
    youtube = account_for("youtube")
    youtube.integration.update!(token_expires_at: 1.hour.from_now)
    published_post(youtube, "vid1")
    bluesky = published_post(account_for("bluesky"), "at://x/app.bsky.feed.post/1")
    stub_request(:get, %r{youtube/v3/videos}).to_return(status: 403, body: { error: { message: "quotaExceeded" } }.to_json)
    stub_request(:get, /public\.api\.bsky\.app/)
      .to_return(body: { posts: [{ uri: bluesky.external_post_id, likeCount: 1 }] }.to_json)
    allow(Rails.error).to receive(:report)

    result = sync("youtube", "bluesky")

    expect(result).to have_attributes(synced: 1, failed: 1)
    expect(bluesky.reload.post_metrics["likes"]).to eq(1)
    expect(Rails.error).not_to have_received(:report)
  end

  it "never reads a post from another workspace" do
    other = create(:workspace)
    other_account = create(:social_account, workspace: other, user: member_of(other), platform_name: "bluesky")
    published_post(other_account, "at://other/app.bsky.feed.post/1")

    sync("bluesky")

    expect(a_request(:get, /public\.api\.bsky\.app/)).not_to have_been_made
  end
end
