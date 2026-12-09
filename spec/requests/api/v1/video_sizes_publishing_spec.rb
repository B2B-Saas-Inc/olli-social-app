# frozen_string_literal: true

require "rails_helper"

# Each network gets the size of a merged video chosen for it, and the
# publisher uploads that size's file.
RSpec.describe "Publishing a size of a merged video", :x_on_plan do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let!(:linkedin) { create(:social_account, workspace: workspace, user: member) }
  let!(:x_account) { create(:social_account, workspace: workspace, user: member, platform_name: "twitter") }
  let(:wide) { sized_video(1920, 1080, 3.megabytes) }
  let(:square) { sized_video(1080, 1080, 2.megabytes) }
  let(:tall) { sized_video(1080, 1920, 1.megabyte) }

  before { Assets::SizeGroup.new(wide).merge([square, tall]) }

  def sized_video(width, height, bytes)
    asset = video_asset(workspace, member, bytes: bytes)
    asset.file.blob.update!(metadata: { "width" => width, "height" => height, "duration" => 12.0, "analyzed" => true })
    asset
  end

  def send_json(verb, path, body)
    public_send(verb, path, headers: auth_headers_for(member), params: body, as: :json)
  end

  def events_by_platform
    workspace.calendar_events.index_by(&:platform)
  end

  it "posts the size Compose sends for each network" do
    send_json(:post, "#{base}/social_posts",
              { social_account_ids: [linkedin.id, x_account.id], content: "Launch", media_asset_id: square.id,
                versions: { twitter: { content: "Launch", media_asset_id: wide.id } } })

    expect(response).to have_http_status(:created)
    expect(events_by_platform["linkedin"].media_asset_id).to eq(square.id)
    expect(events_by_platform["twitter"].media_asset_id).to eq(wide.id)
  end

  describe "a draft" do
    def schedule(draft, account)
      send_json(:post, "#{base}/drafts/#{draft.id}/schedule", { social_account_id: account.id, scheduled_for: 1.day.from_now.iso8601 })
    end

    it "sends each network its best-fitting size by default" do
      send_json(:post, "#{base}/drafts", { draft: { content: "Launch", media_asset_id: wide.id } })
      draft = workspace.drafts.sole
      expect(draft.fit_media_sizes).to be(true)

      sent = %w[linkedin instagram twitter].index_with { |platform| draft.version_for(platform)[:media_asset_id] }
      expect(sent).to eq("linkedin" => square.id, "instagram" => tall.id, "twitter" => wide.id)

      schedule(draft, linkedin)
      expect(response).to have_http_status(:created)
      expect(events_by_platform["linkedin"].media_asset_id).to eq(square.id)
    end

    it "sends the size a network's version names, or the draft's size when fitting is off" do
      send_json(:post, "#{base}/drafts", { draft: { content: "Launch", media_asset_id: wide.id, fit_media_sizes: false,
                                                    variants: { twitter: { size_asset_id: tall.id } } } })
      draft = workspace.drafts.sole

      expect(draft.version_for("linkedin")[:media_asset_id]).to eq(wide.id)
      expect(draft.version_for("twitter")[:media_asset_id]).to eq(tall.id)
    end

    it "ignores a named size that belongs to another video" do
      other = sized_video(1080, 1080, 1.megabyte)
      send_json(:post, "#{base}/drafts", { draft: { content: "Launch", media_asset_id: wide.id, fit_media_sizes: false,
                                                    variants: { linkedin: { size_asset_id: other.id } } } })

      expect(workspace.drafts.sole.version_for("linkedin")[:media_asset_id]).to eq(wide.id)
    end

    it "refuses a size from another workspace" do
      foreign = video_asset(create(:workspace), member)
      send_json(:post, "#{base}/drafts", { draft: { content: "Launch", variants: { linkedin: { size_asset_id: foreign.id } } } })

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it "uploads the chosen size's file to X" do
    allow_any_instance_of(Social::Publishers::Twitter).to receive(:sleep) # rubocop:disable RSpec/AnyInstance
    started = stub_request(:post, "https://api.x.com/2/media/upload/initialize")
              .with(body: hash_including("media_category" => "tweet_video", "total_bytes" => tall.file.byte_size))
              .to_return(body: { data: { id: "m1" } }.to_json)
    segments = stub_request(:post, "https://api.x.com/2/media/upload/m1/append").to_return(body: { data: {} }.to_json)
    stub_request(:post, "https://api.x.com/2/media/upload/m1/finalize")
      .to_return(body: { data: { processing_info: { state: "succeeded" } } }.to_json)
    stub_request(:post, "https://api.x.com/2/tweets").to_return(status: 201, body: { data: { id: "9" } }.to_json)

    event = create(:calendar_event, workspace: workspace, user: member, social_account: x_account, platform: "twitter",
                                    content: "Launch", status: :publishing, media_asset: tall)
    Social::Publisher.new(event).call

    expect(started).to have_been_requested
    expect(segments).to have_been_requested.once
    expect(event.reload.status).to eq("published")
  end
end
