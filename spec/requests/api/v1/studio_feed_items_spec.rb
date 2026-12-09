# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Studio feed items" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/studio" }
  let(:png) { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/studio_post.png"), "image/png") }
  let(:feed) { workspace.rss_feeds.create!(url: "https://blog.example/feed", name: "Blog", creator: workspace.owner) }
  let(:other_feed) { workspace.rss_feeds.create!(url: "https://news.example/feed", name: "News", creator: workspace.owner) }

  def item(in_feed = feed, **attributes)
    in_feed.workspace.rss_feed_items.create!({ rss_feed: in_feed, guid: SecureRandom.uuid, url: "https://blog.example/#{SecureRandom.hex(3)}",
                                               title: "A post" }.merge(attributes))
  end

  def template
    definition = Studio::TemplateSchema.normalize(
      caption: { text: "Caption", bind: "{{title}}" },
      layers: [{ id: "photo", type: "image", x: 0, y: 0, width: 1080, height: 600, bind: "{{image}}" },
               { id: "headline", type: "text", x: 0, y: 700, width: 900, height: 200, text: "Sample", bind: "{{title}}" }]
    )
    workspace.studio_templates.create!(name: "Feed card", created_by: workspace.owner, status: "ready", definition: definition)
  end

  context "with the Free plan" do
    it "is refused" do
      get "#{base}/feed_items", headers: auth_headers_for(member)

      expect(response).to have_http_status(:forbidden)
    end
  end

  context "with the Team plan" do
    before { put_on_plan(workspace, "team") }

    it "lists items newest first with the fields a template can use, and never the image address" do
      older = item(title: "Older", published_at: 2.days.ago)
      newer = item(title: "Newer", description: "Body", author: "Ann Lee", published_at: 1.hour.ago,
                   og_image_url: "https://cdn.example/a.png")
      undated = item(title: "Undated")

      get "#{base}/feed_items", headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data.pluck("id")).to eq([newer.id, older.id, undated.id])
      expect(data.first["attributes"]).to include(
        "title" => "Newer", "description" => "Body", "author" => "Ann Lee", "link" => newer.url,
        "feed_id" => feed.id, "feed_name" => "Blog", "has_image" => true
      )
      expect(data.first["attributes"]).not_to have_key("og_image_url")
      expect(data.second.dig("attributes", "has_image")).to be(false)
    end

    it "filters by feed and stays inside the workspace" do
      mine = item(other_feed)
      item(feed)
      foreign_feed = create(:workspace).then { |w| w.rss_feeds.create!(url: "https://x.example/feed", creator: w.owner) }
      item(foreign_feed)

      get "#{base}/feed_items", params: { feed_id: other_feed.id }, headers: auth_headers_for(member)
      expect(response.parsed_body["data"].pluck("id")).to eq([mine.id])

      get "#{base}/feed_items", headers: auth_headers_for(member)
      expect(response.parsed_body["data"].size).to eq(2)
    end

    describe "an item's picture" do
      before do
        allow(Addrinfo).to receive(:getaddrinfo).and_call_original
        allow(Addrinfo).to receive(:getaddrinfo).with("cdn.example", 443, :INET, :STREAM)
                                                .and_return([Addrinfo.ip("93.184.216.34")])
      end

      it "is served from the API, fetched from the feed's server only once" do
        record = item(og_image_url: "https://cdn.example/a.png")
        stub_request(:get, "https://cdn.example/a.png")
          .to_return(body: Rails.root.join("spec/fixtures/files/studio_post.png").binread, headers: { "Content-Type" => "image/png" })

        2.times { get "#{base}/feed_items/#{record.id}/image", headers: auth_headers_for(member) }

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("image/jpeg")
        expect(a_request(:get, "https://cdn.example/a.png")).to have_been_made.once
      end

      it "is a 404 with a reason when it cannot be fetched" do
        record = item(og_image_url: "http://10.0.0.5/secret.png")

        get "#{base}/feed_items/#{record.id}/image", headers: auth_headers_for(member)

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body.dig("error", "code")).to eq("IMAGE_UNAVAILABLE")
        expect(a_request(:get, "http://10.0.0.5/secret.png")).not_to have_been_made
      end

      it "is not served for another workspace's item" do
        foreign = create(:workspace).then do |w|
          item(w.rss_feeds.create!(url: "https://x.example/feed", creator: w.owner), og_image_url: "https://cdn.example/a.png")
        end

        get "#{base}/feed_items/#{foreign.id}/image", headers: auth_headers_for(member)

        expect(response).to have_http_status(:not_found)
      end
    end

    describe "exporting an image filled from an item" do
      it "remembers the item and puts its link at the end of the Compose draft" do
        record = item(og_image_url: "https://cdn.example/a.png")
        studio = template

        post "#{base}/templates/#{studio.id}/renders",
             params: { file: png, values: { photo: { feed_item_id: record.id }, headline: "A post" }.to_json,
                       caption: "A post", compose: "true", feed_item_id: record.id },
             headers: auth_headers_for(member)

        expect(response).to have_http_status(:created)
        render = studio.studio_renders.sole
        expect(render).to have_attributes(rss_feed_item: record)
        expect(render.values).to eq("photo" => { "feed_item_id" => record.id }, "headline" => "A post")
        draft = workspace.drafts.find(response.parsed_body.dig("meta", "draft_id"))
        expect(draft.content).to eq("A post\n\n#{record.url}")
      end

      it "does not repeat a link the post text already has" do
        record = item
        studio = template

        post "#{base}/templates/#{studio.id}/renders",
             params: { file: png, caption: "Read #{record.url} now", compose: "true", feed_item_id: record.id },
             headers: auth_headers_for(member)

        expect(workspace.drafts.sole.content).to eq("Read #{record.url} now")
      end

      it "refuses a picture or an item from another workspace" do
        foreign = create(:workspace).then { |w| item(w.rss_feeds.create!(url: "https://x.example/feed", creator: w.owner)) }
        studio = template

        post "#{base}/templates/#{studio.id}/renders",
             params: { file: png, values: { photo: { feed_item_id: foreign.id } }.to_json }, headers: auth_headers_for(member)
        expect(response).to have_http_status(:not_found)

        post "#{base}/templates/#{studio.id}/renders", params: { file: png, feed_item_id: foreign.id },
                                                       headers: auth_headers_for(member)
        expect(response).to have_http_status(:not_found)
        expect(workspace.assets.asset_type_image).to be_empty
      end
    end
  end
end
