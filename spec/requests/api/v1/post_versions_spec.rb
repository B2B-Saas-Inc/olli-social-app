# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Per-network post versions", :x_on_plan do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let!(:linkedin) { create(:social_account, workspace: workspace, user: member) }
  let!(:x_account) { create(:social_account, workspace: workspace, user: member, platform_name: "twitter") }
  let(:image) { image_asset(workspace, member) }

  def send_json(verb, path, body)
    public_send(verb, path, headers: auth_headers_for(member), params: body, as: :json)
  end

  def events_by_platform
    workspace.calendar_events.index_by(&:platform)
  end

  it "gives each network its own text, attachment and thread" do
    send_json(:post, "#{base}/social_posts",
              { social_account_ids: [linkedin.id, x_account.id], content: "Original", media_asset_id: image.id,
                scheduled_for: 1.day.from_now.iso8601,
                versions: { twitter: { content: "For X", replies: ["And more"], media_asset_id: nil } } })

    expect(response).to have_http_status(:created)
    expect(events_by_platform["linkedin"]).to have_attributes(content: "Original", media_asset_id: image.id, thread_replies: [])
    expect(events_by_platform["twitter"]).to have_attributes(content: "For X", media_asset_id: nil, thread_replies: ["And more"])
    expect(response.parsed_body["data"].map { |e| e["attributes"]["thread_replies"] }).to include(["And more"])
  end

  it "refuses a version that breaks its network's rules, and creates nothing" do
    send_json(:post, "#{base}/social_posts",
              { social_account_ids: [linkedin.id, x_account.id], content: "Original",
                versions: { twitter: { content: "x", replies: ["y" * 281] } } })

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("X reply 1 allows 280")
    expect(workspace.calendar_events).to be_empty
  end

  it "does not attach another workspace's file through a version" do
    other = create(:workspace)
    theirs = image_asset(other, member_of(other))

    send_json(:post, "#{base}/social_posts",
              { social_account_ids: [linkedin.id], content: "Original",
                versions: { linkedin: { media_asset_id: theirs.id } } })

    expect(response).to have_http_status(:not_found)
    expect(workspace.calendar_events).to be_empty
  end

  it "changes the replies of every occurrence of a repeating thread" do
    send_json(:post, "#{base}/calendar_events",
              { calendar_event: { title: "Weekly", content: "First", social_account_id: x_account.id,
                                  thread_replies: ["Old"], scheduled_for: 1.day.from_now.iso8601,
                                  recurrence: { frequency: "weekly", interval: 1, end_type: "after_occurrences", occurrences: 2 } } })
    first = workspace.calendar_events.order(:scheduled_for).first
    expect(workspace.calendar_events.pluck(:thread_replies)).to eq([["Old"], ["Old"]])

    send_json(:patch, "#{base}/calendar_events/#{first.id}",
              { recurrence_scope: "all", calendar_event: { thread_replies: %w[New Newer] } })

    expect(response).to have_http_status(:ok)
    expect(workspace.calendar_events.pluck(:thread_replies)).to eq([%w[New Newer], %w[New Newer]])
  end

  describe "drafts" do
    let(:variants) { { twitter: { content: "For X", replies: ["And more"] }, linkedin: { media_asset_id: nil } } }

    def create_draft(attributes)
      send_json(:post, "#{base}/drafts", { draft: attributes })
    end

    it "saves the versions and the attachment, and clears versions again" do
      create_draft(content: "Original", media_asset_id: image.id, variants: variants)

      expect(response).to have_http_status(:created)
      draft = workspace.drafts.sole
      expect(draft.version_for("twitter")).to eq(content: "For X", replies: ["And more"], media_asset_id: image.id,
                                                 media_items: [{ "asset_id" => image.id }])
      expect(draft.version_for("linkedin")).to eq(content: "Original", replies: [], media_asset_id: nil, media_items: [])

      send_json(:patch, "#{base}/drafts/#{draft.id}", { draft: { variants: {} } })

      expect(draft.reload.variants).to eq({})
    end

    it "accepts a draft written only for one network, and refuses an empty one" do
      create_draft(content: "", variants: { linkedin: { content: "Only here", replies: [] } })
      expect(response).to have_http_status(:created)

      create_draft(content: "", variants: {})
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "refuses another workspace's file" do
      other = create(:workspace)
      theirs = image_asset(other, member_of(other))

      create_draft(content: "x", variants: { linkedin: { media_asset_id: theirs.id } })
      expect(response).to have_http_status(:unprocessable_content)
      create_draft(content: "x", media_asset_id: theirs.id)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "stays editable after an attached file is removed" do
      create_draft(content: "x", variants: { linkedin: { media_asset_id: image.id } })
      draft = workspace.drafts.sole
      image.destroy!

      expect(draft.reload.update(content: "y")).to be(true)
    end

    it "publishes the version for the chosen account's network" do
      create_draft(content: "Original", media_asset_id: image.id, variants: variants)
      draft = workspace.drafts.sole

      send_json(:post, "#{base}/drafts/#{draft.id}/schedule",
                { social_account_id: x_account.id, scheduled_for: 1.day.from_now.iso8601 })

      expect(response).to have_http_status(:created)
      expect(events_by_platform["twitter"]).to have_attributes(content: "For X", thread_replies: ["And more"], media_asset_id: image.id)
    end
  end
end
