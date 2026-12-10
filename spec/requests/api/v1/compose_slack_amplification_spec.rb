# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Compose Slack amplification" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:user) { workspace.owner }
  let(:accounts) { create_list(:social_account, 3, workspace: workspace, user: user) }
  let!(:integration) do
    create(:integration, workspace: workspace, user: user, platform: "slack", platform_settings: { team_id: "T1" })
  end
  let(:choice) { { team_id: "T1", channel_id: "C123" } }
  let(:send_message) { stub_request(:post, "https://slack.com/api/chat.postMessage").to_return(body: '{"ok":true,"ts":"1"}') }

  before do
    put_on_plan(workspace, "team")
    stub_request(:get, "https://slack.com/api/conversations.info?channel=C123")
      .to_return(body: '{"ok":true,"channel":{"id":"C123","is_channel":true,"is_private":false,"is_archived":false}}')
  end

  def schedule(options = choice)
    params = { social_account_ids: accounts.map(&:id), content: "Launch", scheduled_for: 1.hour.from_now.iso8601, slack_amplification: options }
    post "/v1/workspaces/#{workspace.slug}/social_posts", as: :json, headers: auth_headers_for(user), params: params
  end

  def publish(event, number)
    url = "https://www.linkedin.com/feed/update/urn:li:share:#{number}"
    event.update_columns(status: :published, published_at: Time.current, external_post_id: "p#{number}", external_post_url: url)
    url
  end

  it "creates one card and sends one default message with just the live links once all destinations settle" do
    schedule
    request = SlackAmplification.sole
    first, second, failed = request.calendar_events.order(:id)
    urls = [publish(first, 1), publish(second, 2)]
    expect(SlackAmplification.ready).to be_empty
    DeliverSlackAmplificationJob.perform_now(request.id)
    expect(AmplificationPost.count).to eq(0)
    failed.update_column(:status, :failed)
    expect(SlackAmplification.ready).to include(request)
    expected = "#{user.full_name} just posted:\n- #{urls.join("\n- ")}\nPlease like, comment, and or share/repost to amplify."
    call = send_message.with(body: hash_including("channel" => "C123", "text" => expected))
    2.times { DeliverSlackAmplificationJob.perform_now(request.id) }
    expect(call).to have_been_requested.once
    expect(AmplificationPost.sole.live_links.pluck("url")).to eq(urls)
  end

  it "adds an Amplify button for the post and asks for a suggested comment" do
    schedule
    request = SlackAmplification.sole
    first, *others = request.calendar_events.order(:id)
    others.each { |event| event.update_column(:status, :failed) }
    publish(first, 4)
    blocks = nil
    send_message.with { |r| blocks = JSON.parse(r.body)["blocks"] }

    expect { DeliverSlackAmplificationJob.perform_now(request.id) }.to have_enqueued_job(SuggestAmplificationCommentJob)

    post = AmplificationPost.sole
    expect(post.live_links.sole).to include("id" => "p4", "account_id" => first.social_account_id)
    buttons = blocks.find { |b| b["type"] == "actions" }["elements"]
    expect(buttons.first).to include("action_id" => "amplify_open", "value" => post.id)
    expect(buttons.last["url"]).to include("/amplification/#{post.id}")
  end

  it "appends links to custom copy, and does not duplicate the item or send after an ambiguous response" do
    schedule(choice.merge(message: "Launch day!"))
    request = SlackAmplification.sole
    first, *others = request.calendar_events
    others.each { |event| event.update_column(:status, :failed) }
    url = publish(first, 3)
    call = stub_request(:post, "https://slack.com/api/chat.postMessage")
           .with(body: hash_including("text" => "Launch day!\n- #{url}")).to_timeout
    2.times { DeliverSlackAmplificationJob.perform_now(request.id) }
    expect(call).to have_been_requested.once
    expect(request.reload.status).to eq("unconfirmed")
    expect(AmplificationPost.count).to eq(1)
  end

  it "rejects another team's destination atomically and leaves unrequested posts alone" do
    schedule(choice.merge(team_id: "TOTHER"))
    expect(response).to have_http_status(:unprocessable_entity)
    expect(CalendarEvent.count).to eq(0)
    schedule(nil)
    expect(response).to have_http_status(:created)
    expect(SlackAmplification.count).to eq(0)
  end

  it "keeps the card but does not send when Slack disconnects after scheduling" do
    schedule
    request = SlackAmplification.sole
    request.calendar_events.each { |event| publish(event, 4) }
    integration.disconnect!
    DeliverSlackAmplificationJob.perform_now(request.id)
    expect(request.reload.status).to eq("failed")
    expect(AmplificationPost.sole.live_links.size).to eq(1)
  end

  it "only offers the default message to a workspace with Slack and Amplification access" do
    endpoint = "/v1/workspaces/#{workspace.slug}/social_accounts"
    get endpoint, headers: auth_headers_for(user)
    expect(response.parsed_body.dig("meta", "slack_amplification", "default_message")).to eq(SlackAmplification::DEFAULT_MESSAGE)
    integration.disconnect!
    get endpoint, headers: auth_headers_for(user)
    expect(response.parsed_body.dig("meta", "slack_amplification")).to be_nil
  end

  it "does not accept a request when the Amplification module is turned off" do
    FeatureFlagOverride.create!(workspace: workspace, flag_name: "amplify", enabled: false)
    schedule
    expect(response).to have_http_status(:unprocessable_content)
    expect(CalendarEvent.count).to eq(0)
  end

  it "does not announce a batch with no live URL" do
    schedule
    request = SlackAmplification.sole
    request.calendar_events.update_all(status: :failed)
    DeliverSlackAmplificationJob.perform_now(request.id)
    expect(request.reload.status).to eq("skipped")
    expect(AmplificationPost.count).to eq(0)
  end
end
