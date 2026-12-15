# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Post previews and preview links", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }
  let(:headers) { auth_headers_for(owner) }
  let(:account) do
    create(:social_account, workspace: workspace, user: owner, platform_name: "linkedin", name: "Ada Lovelace",
                            handle: "ada", avatar_url: "https://img.example.com/ada.jpg")
  end
  let(:event) do
    create(:calendar_event, workspace: workspace, user: owner, social_account: account, content: "Hello world", title: "Hi")
  end
  let(:base) { "/v1/workspaces/#{workspace.slug}/calendar_events/#{event.id}" }
  let(:forbidden_keys) do
    %w[id workspace_id workspace calendar_event_id campaign campaign_id user user_id creator assigned_to assigned_to_id email
       engagements link_settings token created_by_id external_post_id social_account_id]
  end

  # The Free plan's sign-off is tested on its own.
  before { allow(Social::Signoff).to receive(:required?).and_return(false) }

  def all_keys(value)
    case value
    when Hash then value.keys.map(&:to_s) + value.values.flat_map { |v| all_keys(v) }
    when Array then value.flat_map { |v| all_keys(v) }
    else []
    end
  end

  describe "GET .../preview" do
    it "returns the shared payload" do
      get "#{base}/preview", headers: headers

      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data.keys).to match_array(%w[platform status scheduled_for published_at content thread_replies external_post_url
                                          account media link_preview youtube])
      expect(data).to include("platform" => "linkedin", "status" => "scheduled", "content" => "Hello world",
                              "thread_replies" => [], "published_at" => nil, "external_post_url" => nil,
                              "media" => [], "link_preview" => nil, "youtube" => nil)
      expect(data["account"]).to eq("name" => "Ada Lovelace", "handle" => "ada", "avatar_url" => "https://img.example.com/ada.jpg",
                                    "account_type" => "personal", "platform" => "linkedin")
    end

    it "lets any workspace member see it" do
      get "#{base}/preview", headers: auth_headers_for(member_of(workspace))

      expect(response).to have_http_status(:ok)
    end

    it "answers 404 to someone outside the workspace" do
      get "#{base}/preview", headers: auth_headers_for(create(:user))

      expect(response).to have_http_status(:not_found)
    end

    it "answers 401 without a sign-in" do
      get "#{base}/preview"

      expect(response).to have_http_status(:unauthorized)
    end

    it "shows the live address only once the post is published" do
      event.update_columns(external_post_url: "https://linkedin.com/feed/update/1")
      get "#{base}/preview", headers: headers
      expect(response.parsed_body.dig("data", "external_post_url")).to be_nil

      event.update_columns(status: CalendarEvent.statuses[:published], published_at: Time.current)
      get "#{base}/preview", headers: headers
      expect(response.parsed_body["data"]).to include("status" => "published",
                                                      "external_post_url" => "https://linkedin.com/feed/update/1")
      expect(response.parsed_body.dig("data", "published_at")).to be_present
    end

    it "lists the files in order, as images or videos" do
      first = image_asset(workspace, owner)
      second = image_asset(workspace, owner)
      event.update!(media_items: [{ "asset_id" => second.id, "alt_text" => "Second" }, { "asset_id" => first.id }])

      get "#{base}/preview", headers: headers

      media = response.parsed_body.dig("data", "media")
      expect(media.pluck("kind")).to eq(%w[image image])
      expect(media.pluck("alt_text")).to eq(["Second", nil])
      expect(media.first.keys).to match_array(%w[kind url thumbnail_url alt_text width height])
      expect(media.first["url"]).to include("/rails/active_storage/blobs/")
      expect(media.first["thumbnail_url"]).to be_nil
    end

    it "marks a video and gives its cover" do
      clip = video_asset(workspace, owner)
      clip.thumbnail.attach(io: StringIO.new("\xFF\xD8\xFF\xE0fake".b), filename: "cover.jpg", content_type: "image/jpeg", identify: false)
      event.update!(media_items: [{ "asset_id" => clip.id }])

      get "#{base}/preview", headers: headers

      media = response.parsed_body.dig("data", "media")
      expect(media.size).to eq(1)
      expect(media.first).to include("kind" => "video")
      expect(media.first["thumbnail_url"]).to include("/rails/active_storage/blobs/")
    end

    it "gives a link card for the first link, from a Feed item the workspace already holds" do
      url = "https://example.com/story"
      workspace.feed_items.create!(source_type: "clip", url: url, canonical_url: url, title: "The story",
                                   description: "All about it", site_name: "Example", image_source_url: "https://example.com/og.jpg")
      event.update!(content: "Read this #{url} and also https://other.example/x")
      allow(LinkPreview).to receive(:new)

      get "#{base}/preview", headers: headers

      expect(response.parsed_body.dig("data", "link_preview")).to eq(
        "url" => url, "title" => "The story", "description" => "All about it",
        "image_url" => "https://example.com/og.jpg", "site_name" => "Example"
      )
      expect(LinkPreview).not_to have_received(:new)
    end

    it "reads the page when the workspace holds nothing, and says nothing when it cannot" do
      url = "https://example.com/new"
      event.update!(content: "See #{url}")
      result = LinkPreview::Result.new(url: url, title: "New", description: "D", site_name: "Ex", image_url: "https://example.com/i.png")
      reader = instance_double(LinkPreview, read: result)
      allow(LinkPreview).to receive(:new).and_return(reader)

      get "#{base}/preview", headers: headers
      expect(response.parsed_body.dig("data", "link_preview")).to include("title" => "New", "image_url" => "https://example.com/i.png")

      allow(reader).to receive(:read).and_raise(PublicWebFetch::Unavailable)
      get "#{base}/preview", headers: headers
      expect(response.parsed_body.dig("data", "link_preview")).to be_nil
    end

    it "gives no link card when the post has files" do
      url = "https://example.com/story"
      workspace.feed_items.create!(source_type: "clip", url: url, canonical_url: url, title: "The story")
      event.update!(content: "Read #{url}", media_items: [{ "asset_id" => image_asset(workspace, owner).id }])

      get "#{base}/preview", headers: headers

      expect(response.parsed_body.dig("data", "link_preview")).to be_nil
      expect(response.parsed_body.dig("data", "media").size).to eq(1)
    end

    it "carries a thread's replies and a YouTube post's title and description" do
      event.update_columns(thread_replies: %w[One Two])
      get "#{base}/preview", headers: headers
      expect(response.parsed_body.dig("data", "thread_replies")).to eq(%w[One Two])

      event.update_columns(platform: "youtube", content: "Describe it", title: "My video")
      get "#{base}/preview", headers: headers
      expect(response.parsed_body.dig("data", "youtube")).to eq("title" => "My video", "description" => "Describe it")
    end

    it "ends with the Olli line on a plan that carries it, as the post will" do
      allow(Social::Signoff).to receive(:required?).and_return(true)

      get "#{base}/preview", headers: headers

      expect(response.parsed_body.dig("data", "content")).to eq("Hello world\n\nPosted via Olli Social")
    end

    it "shows a YouTube description as it is uploaded, with the Olli line on a plan that carries it" do
      allow(Social::Signoff).to receive(:required?).and_return(true)
      event.update_columns(platform: "youtube", content: "Describe it", title: "My video", thread_replies: %w[Ignored])

      get "#{base}/preview", headers: headers

      expect(response.parsed_body.dig("data", "youtube", "description")).to eq("Describe it\n\nPosted via Olli Social")
    end

    it "writes a mention as the name it shows" do
      profile = workspace.mention_profiles.create!(created_by: owner, source_key: "linkedin:urn:li:person:x", name: "Grace")
      event.update!(content: "Thanks #{Mentions::Renderer.token(profile)}!")

      get "#{base}/preview", headers: headers

      expect(response.parsed_body.dig("data", "content")).to eq("Thanks Grace!")
    end
  end

  describe "preview link management" do
    let(:link_url) { "#{base}/preview_link" }

    it "reports no link at first" do
      get link_url, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("data" => nil)
    end

    it "creates a link once, and returns the same one after", :aggregate_failures do
      post link_url, headers: headers
      expect(response).to have_http_status(:created)
      data = response.parsed_body["data"]
      expect(data.keys).to match_array(%w[token url created_at])
      expect(data["token"].length).to be >= 32
      expect(data["url"]).to end_with("/p/#{data["token"]}")

      post link_url, headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]["token"]).to eq(data["token"])

      get link_url, headers: headers
      expect(response.parsed_body["data"]["token"]).to eq(data["token"])
      expect(PostPreviewLink.where(calendar_event_id: event.id).count).to eq(1)
    end

    it "revokes the link, which then stops working" do
      post link_url, headers: headers
      token = response.parsed_body.dig("data", "token")

      delete link_url, headers: headers
      expect(response).to have_http_status(:no_content)

      get link_url, headers: headers
      expect(response.parsed_body).to eq("data" => nil)
      get "/v1/public/post_previews/#{token}"
      expect(response).to have_http_status(:not_found)

      post link_url, headers: headers
      expect(response.parsed_body.dig("data", "token")).not_to eq(token)
    end

    it "answers 204 when there is nothing to revoke" do
      delete link_url, headers: headers

      expect(response).to have_http_status(:no_content)
    end

    it "lets the post's creator manage it, and an admin" do
      author = member_of(workspace)
      mine = create(:calendar_event, workspace: workspace, user: author)
      post "/v1/workspaces/#{workspace.slug}/calendar_events/#{mine.id}/preview_link", headers: auth_headers_for(author)
      expect(response).to have_http_status(:created)

      admin = member_of(workspace, role: :admin)
      delete "/v1/workspaces/#{workspace.slug}/calendar_events/#{mine.id}/preview_link", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:no_content)
    end

    it "refuses a member who may not edit the post" do
      other = member_of(workspace)

      [[:get, nil], [:post, nil], [:delete, nil]].each do |verb, _|
        public_send(verb, link_url, headers: auth_headers_for(other))
        expect(response).to have_http_status(:forbidden), "#{verb} answered #{response.status}"
      end
      expect(PostPreviewLink.count).to eq(0)
    end

    it "answers 404 to someone outside the workspace and 401 to nobody" do
      post link_url, headers: auth_headers_for(create(:user))
      expect(response).to have_http_status(:not_found)

      post link_url
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "GET /v1/public/post_previews/:token" do
    let(:link) { PostPreviewLink.active_for(event, created_by: owner) }

    it "shows the post without a sign-in, and nothing else", :aggregate_failures do
      event.update!(content: "Hello", assigned_to: member_of(workspace), campaign: create(:campaign, workspace: workspace))
      event.update_columns(external_post_url: "https://linkedin.com/x")

      get "/v1/public/post_previews/#{link.token}"

      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to include("no-store")
      body = response.parsed_body
      expect(body.keys).to eq(["data"])
      expect(body["data"]).to include("platform" => "linkedin", "content" => "Hello", "external_post_url" => nil)
      expect(all_keys(body) & forbidden_keys).to be_empty
      expect(response.body).not_to include(workspace.name, owner.email, event.id, workspace.id)
    end

    it "matches the signed-in preview" do
      get "#{base}/preview", headers: headers
      signed_in = response.parsed_body["data"]

      get "/v1/public/post_previews/#{link.token}"

      expect(response.parsed_body["data"]).to eq(signed_in)
    end

    it "notes the view" do
      expect { get "/v1/public/post_previews/#{link.token}" }.to change { link.reload.last_viewed_at }.from(nil)
    end

    it "answers 404 alike for an unknown token, a revoked one, and a post that is gone", :aggregate_failures do
      get "/v1/public/post_previews/nope-#{SecureRandom.hex(8)}"
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "not_found")
      expect(response.headers["Cache-Control"]).to include("no-store")

      token = link.token
      link.revoke!
      get "/v1/public/post_previews/#{token}"
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "not_found")

      fresh = PostPreviewLink.active_for(event)
      event.destroy!
      get "/v1/public/post_previews/#{fresh.token}"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /v1/post_previews/:token/resolve" do
    let(:link) { PostPreviewLink.active_for(event) }

    it "points a workspace member at the post" do
      get "/v1/post_previews/#{link.token}/resolve", headers: auth_headers_for(member_of(workspace))

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("data" => { "workspace_id" => workspace.id, "calendar_event_id" => event.id })
    end

    it "answers 404 to a signed-in person from another workspace" do
      get "/v1/post_previews/#{link.token}/resolve", headers: auth_headers_for(create(:user))

      expect(response).to have_http_status(:not_found)
    end

    it "answers 404 for a revoked or unknown token" do
      token = link.token
      link.revoke!

      get "/v1/post_previews/#{token}/resolve", headers: headers
      expect(response).to have_http_status(:not_found)
      get "/v1/post_previews/unknown/resolve", headers: headers
      expect(response).to have_http_status(:not_found)
    end

    it "needs a sign-in" do
      get "/v1/post_previews/#{link.token}/resolve"

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
