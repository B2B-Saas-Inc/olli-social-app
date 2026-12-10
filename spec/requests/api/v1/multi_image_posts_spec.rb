# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Posts with several images", :x_on_plan do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let!(:linkedin) { create(:social_account, workspace: workspace, user: member) }
  let!(:x_account) { create(:social_account, workspace: workspace, user: member, platform_name: "twitter") }
  let(:images) { Array.new(3) { image_asset(workspace, member) } }
  let(:items) { images.map.with_index(1) { |image, n| { asset_id: image.id, alt_text: "Picture #{n}" } } }

  def send_json(verb, path, body)
    public_send(verb, path, headers: auth_headers_for(member), params: body, as: :json)
  end

  def stored(list)
    list.map { |item| item.transform_keys(&:to_s) }
  end

  it "schedules every image, in order, with its description, and returns the list" do
    send_json(:post, "#{base}/social_posts",
              { social_account_ids: [linkedin.id, x_account.id], content: "Gallery", media_items: items,
                scheduled_for: 1.day.from_now.iso8601 })

    expect(response).to have_http_status(:created)
    events = workspace.calendar_events.to_a
    expect(events.map(&:media_items)).to all(eq(stored(items)))
    expect(events.map(&:media_asset_id)).to all(eq(images.first.id))
    expect(events.map(&:publishing_alt_text)).to all(eq("Picture 1"))
    expect(response.parsed_body["data"].first.dig("attributes", "media_items")).to eq(stored(items))
  end

  it "lets one network have its own images" do
    send_json(:post, "#{base}/social_posts",
              { social_account_ids: [linkedin.id, x_account.id], content: "Gallery", media_items: items,
                scheduled_for: 1.day.from_now.iso8601, versions: { twitter: { media_items: [{ asset_id: images.last.id }] } } })

    expect(response).to have_http_status(:created)
    by_platform = workspace.calendar_events.index_by(&:platform)
    expect(by_platform["twitter"].media_items).to eq([{ "asset_id" => images.last.id }])
    expect(by_platform["linkedin"].media_items.size).to eq(3)
  end

  it "refuses more images than a chosen network takes, and creates nothing" do
    bluesky = create(:social_account, workspace: workspace, user: member, platform_name: "bluesky", external_id: "did:plc:#{"a" * 24}")
    five = Array.new(5) { { asset_id: image_asset(workspace, member).id } }

    send_json(:post, "#{base}/social_posts", { social_account_ids: [bluesky.id, linkedin.id], content: "Too many", media_items: five })

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Bluesky takes up to 4 images in one post; this post has 5.")
    expect(workspace.calendar_events).to be_empty
  end

  it "refuses another workspace's file in the list" do
    other = create(:workspace)
    theirs = image_asset(other, member_of(other))

    send_json(:post, "#{base}/social_posts",
              { social_account_ids: [linkedin.id], content: "x", media_items: [{ asset_id: images.first.id }, { asset_id: theirs.id }] })

    expect(response).to have_http_status(:unprocessable_content)
    expect(workspace.calendar_events).to be_empty
  end

  it "still takes one file as media_asset_id, as older clients send it" do
    send_json(:post, "#{base}/social_posts", { social_account_ids: [linkedin.id], content: "One", media_asset_id: images.first.id })

    expect(workspace.calendar_events.sole.media_items).to eq([{ "asset_id" => images.first.id }])
  end

  describe "editing a scheduled post" do
    let(:event) do
      create(:calendar_event, workspace: workspace, user: member, social_account: linkedin, content: "Gallery",
                              scheduled_for: 1.day.from_now, media_items: items)
    end

    it "reorders the images and changes their descriptions" do
      reordered = [items.last.merge(alt_text: "Now first"), items.first]
      send_json(:patch, "#{base}/calendar_events/#{event.id}", { calendar_event: { media_items: reordered } })

      expect(response).to have_http_status(:ok)
      expect(event.reload).to have_attributes(media_items: stored(reordered), media_asset_id: images.last.id, publishing_alt_text: "Now first")
    end

    it "keeps the list when an older client sends back the same first file" do
      send_json(:patch, "#{base}/calendar_events/#{event.id}", { calendar_event: { content: "New words", media_asset_id: images.first.id } })

      expect(response).to have_http_status(:ok)
      expect(event.reload).to have_attributes(content: "New words", media_items: stored(items))
    end

    it "replaces the list when an older client picks one other file" do
      send_json(:patch, "#{base}/calendar_events/#{event.id}",
                { calendar_event: { media_asset_id: images.last.id, publishing_alt_text: "The new one" } })

      expect(event.reload.media_items).to eq([{ "asset_id" => images.last.id, "alt_text" => "The new one" }])
    end

    it "gives every occurrence of a repeating post the new list" do
      send_json(:post, "#{base}/calendar_events",
                { calendar_event: { title: "Weekly", content: "First", social_account_id: linkedin.id, media_items: items.first(1),
                                    scheduled_for: 1.day.from_now.iso8601,
                                    recurrence: { frequency: "weekly", interval: 1, end_type: "after_occurrences", occurrences: 2 } } })
      first = workspace.calendar_events.order(:scheduled_for).first

      send_json(:patch, "#{base}/calendar_events/#{first.id}", { recurrence_scope: "all", calendar_event: { media_items: items } })

      expect(response).to have_http_status(:ok)
      expect(workspace.calendar_events.where(title: "Weekly").map { |e| [e.media_items, e.media_asset_id] })
        .to all(eq([stored(items), images.first.id]))
    end
  end

  it "keeps a Library file that a waiting post lists after the first" do
    create(:calendar_event, workspace: workspace, user: member, social_account: linkedin, content: "Gallery",
                            scheduled_for: 1.day.from_now, media_items: items)

    expect(images.last.destroy).to be(false)
    expect(images.last.errors.full_messages.join).to include("attached to a scheduled post")
  end

  describe "drafts" do
    it "saves the list and a network's own list" do
      send_json(:post, "#{base}/drafts",
                { draft: { content: "Gallery", media_items: items, variants: { twitter: { media_items: [{ asset_id: images.second.id }] } } } })

      expect(response).to have_http_status(:created)
      draft = workspace.drafts.sole
      expect(draft).to have_attributes(media_items: stored(items), media_asset_id: images.first.id)
      expect(draft.version_for("linkedin")[:media_items]).to eq(stored(items))
      expect(draft.version_for("twitter")).to include(media_asset_id: images.second.id, media_items: [{ "asset_id" => images.second.id }])
      expect(response.parsed_body.dig("data", "attributes", "media_items")).to eq(stored(items))
    end

    it "schedules a draft with every image, in order" do
      send_json(:post, "#{base}/drafts", { draft: { content: "Gallery", media_items: items } })

      send_json(:post, "#{base}/drafts/#{workspace.drafts.sole.id}/schedule",
                { social_account_id: linkedin.id, scheduled_for: 1.day.from_now.iso8601 })

      expect(response).to have_http_status(:created)
      expect(workspace.calendar_events.sole.media_items).to eq(stored(items))
    end

    it "says so when a listed file was removed" do
      send_json(:post, "#{base}/drafts", { draft: { content: "Gallery", media_items: items } })
      draft = workspace.drafts.sole
      images.last.destroy!

      send_json(:post, "#{base}/drafts/#{draft.id}/schedule", { social_account_id: linkedin.id, scheduled_for: 1.day.from_now.iso8601 })

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("A file attached to this draft was removed.")
    end

    it "refuses another workspace's file in a list" do
      other = create(:workspace)
      theirs = image_asset(other, member_of(other))

      send_json(:post, "#{base}/drafts", { draft: { content: "x", media_items: [{ asset_id: theirs.id }] } })
      expect(response).to have_http_status(:unprocessable_content)
      send_json(:post, "#{base}/drafts", { draft: { content: "x", variants: { linkedin: { media_items: [{ asset_id: theirs.id }] } } } })
      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
