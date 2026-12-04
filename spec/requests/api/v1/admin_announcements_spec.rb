# frozen_string_literal: true

require "rails_helper"

# An announcement was only saved, so open apps found it on their next poll and
# the dashboard list did not refresh at all. It is now pushed to each recipient.
RSpec.describe "Admin announcements", type: :request do
  include ActiveJob::TestHelper

  let(:admin) { create(:user, :superadmin) }
  let!(:workspace) { create(:workspace) }
  let!(:other_workspace) { create(:workspace) }
  let!(:member) { create(:workspace_membership, workspace: workspace).user }

  before { ActionCable.server.pubsub.clear }

  def announce(target: "all", channels: nil)
    params = { title: "Maintenance tonight", message: "Back by noon.", target: target, channels: channels }.compact
    post "/v1/admin/notifications", params: params, headers: auth_headers_for(admin), as: :json
  end

  def stream_for(user, in_workspace)
    "notifications_#{user.id}_#{in_workspace.id}"
  end

  def pushed_to(user, in_workspace)
    ActionCable.server.pubsub.broadcasts(stream_for(user, in_workspace)).map { |payload| JSON.parse(payload) }
  end

  def expect_pushed_once(user, in_workspace)
    notification = Notification.find_by!(user: user, notification_type: "system_announcement")
    messages = pushed_to(user, in_workspace)

    expect(messages.size).to eq(1)
    expect(messages.first["type"]).to eq("new_notification")
    expect(messages.first.dig("notification", "id")).to eq(notification.id)
    expect(messages.first.dig("notification", "attributes", "title")).to eq("Maintenance tonight")
  end

  it "pushes each recipient their own announcement when sent to everyone" do
    perform_enqueued_jobs { announce }

    expect(response).to have_http_status(:created)
    expect(response.parsed_body["recipients_count"]).to eq(3)
    expect_pushed_once(workspace.owner, workspace)
    expect_pushed_once(member, workspace)
    expect_pushed_once(other_workspace.owner, other_workspace)
  end

  it "pushes only to the members of the targeted workspaces" do
    perform_enqueued_jobs { announce(target: [workspace.id]) }

    expect(response.parsed_body["recipients_count"]).to eq(2)
    expect_pushed_once(workspace.owner, workspace)
    expect_pushed_once(member, workspace)
    expect(pushed_to(other_workspace.owner, other_workspace)).to be_empty
  end

  def join(user, in_workspace, since:, status: :active)
    create(:workspace_membership, user: user, workspace: in_workspace, status: status, created_at: since)
  end

  def announced_in(user)
    Notification.where(user: user, notification_type: "system_announcement").map(&:workspace)
  end

  it "files a targeted announcement in the targeted workspace, not the recipient's oldest one" do
    user = create(:user)
    join(user, other_workspace, since: 2.days.ago)
    join(user, workspace, since: 1.day.ago)

    perform_enqueued_jobs { announce(target: [workspace.id]) }

    expect(announced_in(user)).to eq([workspace])
    expect_pushed_once(user, workspace)
    expect(pushed_to(user, other_workspace)).to be_empty
  end

  it "sends one announcement to someone in several targeted workspaces, in the one they joined first" do
    third_workspace = create(:workspace)
    user = create(:user)
    join(user, other_workspace, since: 3.days.ago)
    join(user, third_workspace, since: 2.days.ago)
    join(user, workspace, since: 1.day.ago)

    perform_enqueued_jobs { announce(target: [workspace.id, third_workspace.id]) }

    expect(announced_in(user)).to eq([third_workspace])
    expect(response.parsed_body["recipients_count"]).to eq(4)
    expect_pushed_once(user, third_workspace)
  end

  it "passes over a targeted workspace where the recipient's membership is not active" do
    third_workspace = create(:workspace)
    user = create(:user)
    join(user, workspace, since: 2.days.ago, status: :inactive)
    join(user, third_workspace, since: 1.day.ago)

    announce(target: [workspace.id, third_workspace.id])

    expect(announced_in(user)).to eq([third_workspace])
  end

  it "files an announcement to everyone in the recipient's oldest active workspace" do
    user = create(:user)
    join(user, workspace, since: 3.days.ago, status: :inactive)
    join(user, other_workspace, since: 2.days.ago)
    join(user, create(:workspace), since: 1.day.ago)

    announce

    expect(announced_in(user)).to eq([other_workspace])
  end

  def member_with(**attributes)
    create(:workspace_membership, workspace: workspace, user: create(:user, **attributes)).user
  end

  it "pushes nothing to accounts that get no announcement" do
    disabled = member_with(disabled_at: Time.current)
    unconfirmed = member_with(confirmed_at: nil)

    perform_enqueued_jobs { announce }

    expect(pushed_to(disabled, workspace)).to be_empty
    expect(pushed_to(unconfirmed, workspace)).to be_empty
  end

  it "leaves disabled and unconfirmed members out of a targeted announcement and its count" do
    disabled = member_with(disabled_at: Time.current)
    unconfirmed = member_with(confirmed_at: nil)

    perform_enqueued_jobs { announce(target: [workspace.id]) }

    expect(announced_in(disabled)).to be_empty
    expect(announced_in(unconfirmed)).to be_empty
    expect(response.parsed_body["recipients_count"]).to eq(2)
    expect(AdminAuditLog.last.metadata["recipients_count"]).to eq(2)
    expect_pushed_once(member, workspace)
  end

  it "leaves the pushing to a job, outside the request" do
    announce

    expect(enqueued_jobs.pluck("job_class")).to eq(["AnnouncementBroadcastJob"])
    expect(pushed_to(member, workspace)).to be_empty
  end

  it "splits a large send into batches that together reach everyone" do
    stub_const("Api::V1::Admin::NotificationsController::BROADCAST_BATCH_SIZE", 2)

    announce

    expect(enqueued_jobs.map { |job| job["arguments"].first.size }).to eq([2, 1])
    perform_enqueued_jobs
    expect_pushed_once(workspace.owner, workspace)
    expect_pushed_once(member, workspace)
    expect_pushed_once(other_workspace.owner, other_workspace)
  end

  it "sends no email or Slack message, whatever channels are asked for" do
    create(:integration, workspace: workspace, user: workspace.owner, platform: "slack")

    announce(channels: %w[in_app email slack])

    expect(enqueued_jobs.pluck("job_class")).to eq(["AnnouncementBroadcastJob"])
    expect { perform_enqueued_jobs }.not_to(change { ActionMailer::Base.deliveries.size })
    expect(enqueued_jobs).to be_empty
    expect(a_request(:any, /slack\.com/)).not_to have_been_made
  end

  it "saves the announcement without pushing it to someone who turned in-app system notices off" do
    preference = NotificationPreference.for(member, workspace)
    preference.update_preferences("system" => { "in_app" => false })

    expect { perform_enqueued_jobs { announce } }.not_to change(NotificationPreference, :count)

    expect(Notification.where(user: member).count).to eq(1)
    expect(pushed_to(member, workspace)).to be_empty
    expect_pushed_once(workspace.owner, workspace)
  end

  it "keeps the announcements when the push cannot be scheduled" do
    allow(AnnouncementBroadcastJob).to receive(:perform_later).and_raise(StandardError, "queue unavailable")

    announce

    expect(response).to have_http_status(:created)
    expect(Notification.where(notification_type: "system_announcement").count).to eq(3)
  end

  it "schedules nothing for an announcement it refuses" do
    announce(target: "somewhere")

    expect(response).to have_http_status(:unprocessable_content)
    expect(enqueued_jobs).to be_empty
  end
end
