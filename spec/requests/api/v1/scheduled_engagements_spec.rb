# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Scheduling a post with engagements" do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:author) { create(:social_account, workspace: workspace, user: user) }
  let(:actor) { create(:social_account, workspace: workspace, user: user) }
  let(:choice) { { target_id: author.id, actor_id: actor.id, kind: "comment", body: "Here is the source.", delay_minutes: 5 } }

  before do
    actor.integration.update!(scopes: %w[w_member_social_feed])
    stub_const("ENV", ENV.to_h.merge("SCHEDULED_LINKEDIN_ACTIONS" => "like,comment,repost"))
  end

  def schedule(*actions)
    post "/v1/workspaces/#{workspace.slug}/social_posts", headers: auth_headers_for(user), as: :json,
         params: { social_account_ids: [author.id], content: "Announcement", scheduled_for: 1.hour.from_now.iso8601,
                   engagements: actions }
  end

  it "waits for actual publication plus the delay and sends once as the selected actor" do
    schedule(choice)
    expect(response).to have_http_status(:created)
    action = ScheduledEngagement.sole
    expect(ScheduledEngagement.due).to be_empty
    event = action.calendar_event
    event.update_columns(status: :published, published_at: Time.current, external_post_id: "urn:li:share:12")
    DeliverEngagementJob.perform_now(action.id)
    expect(action.reload.status).to eq("pending")
    event.update_column(:published_at, 6.minutes.ago)
    call = stub_request(:post, "https://api.linkedin.com/rest/socialActions/urn%3Ali%3Ashare%3A12/comments")
           .with(body: hash_including("actor" => "urn:li:person:#{actor.external_id}", "message" => { "text" => choice[:body] }))
           .to_return(status: 201, body: '{"id":"c1"}')
    2.times { DeliverEngagementJob.perform_now(action.id) }
    expect(call).to have_been_requested.once
    expect(action.reload.status).to eq("sent")
  end

  it "rejects duplicates and inaccessible actors without saving even the post" do
    stranger = create(:social_account)
    [[choice, choice], [choice.merge(actor_id: stranger.id)], [choice.merge(delay_minutes: -1)],
     [choice.merge(kind: 'unknown')], [choice.merge(body: ' ')]].each do |actions|
      expect { schedule(*actions) }.not_to change(CalendarEvent, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  it "does not retry an ambiguous remote write" do
    schedule(choice)
    action = ScheduledEngagement.sole
    action.calendar_event.update_columns(status: :published, published_at: 6.minutes.ago, external_post_id: "urn:li:share:12")
    call = stub_request(:post, %r{api\.linkedin\.com/rest/socialActions/}).to_timeout
    2.times { DeliverEngagementJob.perform_now(action.id) }
    expect(call).to have_been_requested.once
    expect(action.reload.status).to eq("unconfirmed")
  end

  it "does not send if the actor disconnects after scheduling" do
    schedule(choice)
    action = ScheduledEngagement.sole
    action.calendar_event.update_columns(status: :published, published_at: 6.minutes.ago, external_post_id: "urn:li:share:12")
    actor.update!(status: :inactive)
    DeliverEngagementJob.perform_now(action.id)
    expect(action.reload.status).to eq("failed")
    expect(action.calendar_event.reload).to be_status_published
  end
end
