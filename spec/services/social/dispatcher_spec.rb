# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::Dispatcher do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:account) { create(:social_account, workspace: workspace, user: user) }

  def event(**attributes)
    create(:calendar_event, workspace: workspace, user: user, content: "x",
                            social_account: account, scheduled_for: 1.minute.ago, **attributes)
  end

  it "claims and queues a due post exactly once" do
    due = event

    expect { 2.times { described_class.dispatch_due } }.to have_enqueued_job(PublishSocialPostJob).once
    expect(due.reload.status).to eq("publishing")
  end

  it "never sends calendar entries without a social account, however old" do
    planning = create(:calendar_event, workspace: workspace, user: user, scheduled_for: 1.minute.ago)

    expect { described_class.dispatch_due }.not_to have_enqueued_job
    expect(planning.reload.status).to eq("scheduled")
  end

  it "leaves future posts alone" do
    event(scheduled_for: 1.hour.from_now)

    expect { described_class.dispatch_due }.not_to have_enqueued_job
  end

  it "reports a long overdue post instead of sending it late" do
    old = event(scheduled_for: 1.day.ago)

    expect { described_class.dispatch_due }.not_to have_enqueued_job(PublishSocialPostJob)
    expect(old.reload).to have_attributes(status: "failed", publish_error: described_class::MISSED_MESSAGE)
  end

  it "fails an interrupted send rather than repeating it" do
    stuck = event(status: :publishing, publish_started_at: 1.hour.ago)

    expect { described_class.dispatch_due }.not_to have_enqueued_job(PublishSocialPostJob)
    expect(stuck.reload.status).to eq("failed")
  end

  it "does not send a post that was rescheduled after the scheduler read it as due" do
    due = event
    allow(described_class).to receive(:publish_now).and_wrap_original do |original, read, **options|
      CalendarEvent.where(id: read.id).update_all(scheduled_for: 2.hours.from_now)
      original.call(read, **options)
    end

    expect { described_class.dispatch_due }.not_to have_enqueued_job(PublishSocialPostJob)
    expect(due.reload.status).to eq("scheduled")
    expect(due.scheduled_for).to be > 1.hour.from_now
  end

  it "keeps the new time of an overdue post rescheduled after the scheduler read it as missed" do
    old = event(scheduled_for: 1.day.ago)
    allow(Social::Publisher).to receive(:new).and_wrap_original do |original, read|
      CalendarEvent.where(id: read.id).update_all(scheduled_for: 1.hour.from_now)
      original.call(read)
    end

    described_class.dispatch_due

    expect(old.reload).to have_attributes(status: "scheduled", publish_error: nil)
  end

  it "still sends a post at once when someone asks, whatever its scheduled time" do
    later = event(scheduled_for: 1.day.from_now)

    expect(described_class.publish_now(later)).to be(true)
    expect(later.reload.status).to eq("publishing")
  end

  it "gives the scheduler and sends workers of their own" do
    workers = YAML.safe_load(ERB.new(Rails.root.join("config/queue.yml").read).result, aliases: true).dig("production", "workers")
    recurring = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true)

    expect(workers.pluck("queues")).to include(["dispatch"], ["publishing"])
    expect(recurring.dig("production", "publish_due_social_posts", "queue")).to eq("dispatch")
    expect(Recurring::PublishDueSocialPostsJob.new.queue_name).to eq("dispatch")
    expect([PublishSocialPostJob, YoutubeProcessingJob].map { |job| job.new.queue_name }).to all(eq("publishing"))
  end

  it "runs a claimed job only once" do
    claimed = event(status: :publishing)
    publisher = instance_double(Social::Publisher, call: true)
    allow(Social::Publisher).to receive(:new).and_return(publisher)

    2.times { PublishSocialPostJob.perform_now(claimed.id) }

    expect(publisher).to have_received(:call).once
  end
end
