# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::Publisher, "#call" do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:account) { create(:social_account, workspace: workspace, user: user) }
  let(:adapter) { instance_double(Social::Publishers::Linkedin) }
  let!(:event) do
    create(:calendar_event, workspace: workspace, user: user, social_account: account, content: "Hello", status: :publishing)
  end

  before do
    allow(Social::Publishers::Linkedin).to receive(:new).and_return(adapter)
    allow(adapter).to receive(:publish).and_return(id: "urn:li:share:9", url: "https://www.linkedin.com/feed/update/9")
  end

  def queued(name)
    enqueued_jobs.select { |job| job["job_class"] == "FanOutWebhookEventJob" && job["arguments"].first == name }
  end

  it "emits post.published once, when the post goes out" do
    described_class.new(event).call

    expect(queued("post.published").size).to eq(1)
    expect(queued("post.failed")).to be_empty
    expect(queued("post.published").first["arguments"][1]).to eq(event.id)
    expect(event.reload.status).to eq("published")
  end

  it "does not emit again for a post already recorded as published" do
    event.update_columns(status: CalendarEvent.statuses[:published])

    described_class.new(event).call

    expect(queued("post.published")).to be_empty
  end

  it "emits post.failed with an error code when the network refuses the post" do
    allow(adapter).to receive(:publish).and_raise(Social::PublishError, "Too long")

    described_class.new(event).call

    expect(event.reload.status).to eq("failed")
    expect(queued("post.failed").size).to eq(1)
    expect(queued("post.failed").first["arguments"].last).to eq("publish_rejected")
  end

  it "gives a code for a blocked post" do
    account.update!(status: :inactive)

    described_class.new(event).call

    expect(queued("post.failed").first["arguments"].last).to eq("account_disconnected")
  end

  it "emits post.failed only when the row actually changed" do
    publisher = described_class.new(event)
    publisher.fail!("first", from: :publishing, code: "x")
    publisher.fail!("second", from: :publishing, code: "x")

    expect(queued("post.failed").size).to eq(1)
  end

  it "reports a missed post with its own code" do
    event.update_columns(status: CalendarEvent.statuses[:scheduled], scheduled_for: 1.day.ago)

    Social::Dispatcher.dispatch_due

    expect(queued("post.failed").first["arguments"].last).to eq("missed_schedule")
  end

  it "never lets a webhook problem change the outcome of publishing" do
    allow(FanOutWebhookEventJob).to receive(:perform_later).and_raise(StandardError, "queue is down")

    expect { described_class.new(event).call }.not_to raise_error

    expect(event.reload.status).to eq("published")
  end

  it "makes no HTTP request itself" do
    workspace.webhook_endpoints.create!(url: "https://hooks.example.com/olli", events: %w[post.published])
    stub = stub_request(:post, "https://hooks.example.com/olli")

    described_class.new(event).call

    expect(stub).not_to have_been_requested
  end
end
