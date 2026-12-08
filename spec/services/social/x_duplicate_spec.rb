# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::XDuplicate, :x_on_plan do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace, role: :admin) }
  let(:content) { "Shipping notes for this week" }
  let(:first) { x_account("one") }
  let(:second) { x_account("two") }

  def x_account(external_id, owner: user, in_workspace: workspace)
    create(:social_account, workspace: in_workspace, user: owner, platform_name: "twitter", external_id: external_id)
  end

  def queued_post(account, text: content, at: 1.day.from_now, status: :scheduled, **attributes)
    build(:calendar_event, workspace: account.workspace, user: account.user, social_account: account,
                           content: text, scheduled_for: at, status: status, **attributes)
  end

  def compose(accounts, **)
    Social::Composer.new(workspace: workspace, user: user)
                    .call(account_ids: accounts.map(&:id), content: content, **)
  end

  it "refuses one request that sends a post to two X accounts" do
    expect { compose([first, second]) }
      .to raise_error(Social::Composer::Invalid, /more than one account/)
    expect(CalendarEvent.count).to eq(0)
    expect(PublishSocialPostJob).not_to have_been_enqueued
  end

  it "still sends one post to X and another network together" do
    linkedin = create(:social_account, workspace: workspace, user: user)

    expect(compose([first, linkedin]).size).to eq(2)
  end

  %i[scheduled publishing published].each do |status|
    it "refuses text another X account already has #{status}, ignoring case and spacing" do
      queued_post(first, status: status).save!
      repeat = queued_post(second, text: "  SHIPPING notes\n for this week ", at: 3.days.from_now)

      expect(repeat).not_to be_valid
      expect(repeat.errors.full_messages).to include(described_class::MESSAGE)
    end
  end

  it "allows different text, the same account, a failed original and posts far apart" do
    queued_post(first).save!
    queued_post(x_account("three"), text: "Failed one", status: :failed).save!

    expect(queued_post(second, text: "Something else")).to be_valid
    expect(queued_post(first, at: 2.days.from_now)).to be_valid
    expect(queued_post(second, text: "Failed one")).to be_valid
    expect(queued_post(second, at: 45.days.from_now)).to be_valid
  end

  it "treats the same X account connected by two people as one account" do
    colleague = member_of(workspace)
    queued_post(first).save!

    expect(queued_post(x_account("one", owner: colleague))).to be_valid
  end

  it "does not compare across workspaces" do
    queued_post(first).save!
    other = create(:workspace)

    expect(queued_post(x_account("two", owner: member_of(other), in_workspace: other))).to be_valid
  end

  it "refuses moving a queued post into range of its twin" do
    queued_post(first).save!
    later = queued_post(second, at: 45.days.from_now)
    later.save!

    expect(later.update(scheduled_for: 2.days.from_now)).to be(false)
  end

  it "lets a whole queued series move to another X account" do
    series = workspace.recurrence_series.create!(frequency: "weekly", interval: 1, end_type: "after_occurrences",
                                                 occurrences: 2, days_of_week: [1])
    events = [1, 8].map.with_index do |days, index|
      queued_post(first, at: days.days.from_now, recurrence_series: series, occurrence_index: index).tap(&:save!)
    end

    events.first.social_account = second

    expect(events.first).to be_valid
  end

  describe "at send time" do
    def claimed(account)
      queued_post(account, status: :publishing, publish_started_at: Time.current).tap { |event| event.save!(validate: false) }
    end

    it "does not send text another account has already posted" do
      queued_post(first, status: :published, at: 1.hour.ago).save!
      event = claimed(second)

      Social::Publisher.new(event).call

      expect(event.reload).to have_attributes(status: "failed", publish_error: described_class::MESSAGE)
      expect(a_request(:any, /api\.x\.com/)).not_to have_been_made
    end

    it "sends the first of two queued copies" do
      event = claimed(first)
      queued_post(second, at: 2.days.from_now).save!(validate: false)
      stub_request(:post, "https://api.x.com/2/tweets").to_return(status: 201, body: { data: { id: "1" } }.to_json)

      Social::Publisher.new(event).call

      expect(event.reload.status).to eq("published")
    end
  end
end
