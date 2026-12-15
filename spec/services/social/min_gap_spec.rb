# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::MinGap do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:account) { create(:social_account, workspace: workspace, user: user) }
  let(:now) { Time.zone.parse("2026-12-10 12:00:00") }

  def post_at(time, status: :scheduled, account: self.account, **attributes)
    create(:calendar_event, workspace: workspace, user: user, social_account: account, content: "x",
                            scheduled_for: time, status: status, **attributes)
  end

  it "allows a post when nothing is near" do
    post_at(now - 2.hours)
    post_at(now + 2.hours)

    expect { described_class.check!(account, now) }.not_to raise_error
  end

  it "allows posts exactly the gap apart" do
    post_at(now - 60.minutes)
    post_at(now + 60.minutes)

    expect { described_class.check!(account, now) }.not_to raise_error
  end

  %i[scheduled publishing processing published].each do |status|
    it "refuses a post within the gap of a #{status} one, saying when the next slot opens" do
      post_at(now - 59.minutes, status: status)

      expect { described_class.check!(account, now) }
        .to raise_error(described_class::Violation) { |error| expect(error.next_allowed_at).to eq(now + 1.minute) }
    end
  end

  it "ignores failed posts" do
    post_at(now - 5.minutes, status: :failed)

    expect { described_class.check!(account, now) }.not_to raise_error
  end

  it "counts a later post as well as an earlier one" do
    post_at(now + 30.minutes)

    expect { described_class.check!(account, now) }
      .to raise_error(described_class::Violation) { |error| expect(error.next_allowed_at).to eq(now + 90.minutes) }
  end

  it "points past the latest of several posts in the way" do
    post_at(now - 30.minutes)
    post_at(now + 20.minutes)

    expect { described_class.check!(account, now) }
      .to raise_error(described_class::Violation) { |error| expect(error.next_allowed_at).to eq(now + 80.minutes) }
  end

  it "uses the time a post went out, not the time it was scheduled for" do
    post_at(now - 3.hours, status: :published, published_at: now - 10.minutes)

    expect { described_class.check!(account, now) }.to raise_error(described_class::Violation)
  end

  it "looks only at the same account" do
    post_at(now, account: create(:social_account, workspace: workspace, user: user))

    expect { described_class.check!(account, now) }.not_to raise_error
  end

  it "ignores planning entries without an account" do
    create(:calendar_event, workspace: workspace, user: user, scheduled_for: now)

    expect { described_class.check!(account, now) }.not_to raise_error
  end

  it "uses the account's own gap when it has one" do
    post_at(now - 10.minutes)
    account.update!(min_gap_minutes: 5)

    expect { described_class.check!(account, now) }.not_to raise_error
    account.update!(min_gap_minutes: 30)
    expect { described_class.check!(account, now) }.to raise_error(described_class::Violation)
  end

  it "is off for a gap of 0" do
    post_at(now)
    account.update!(min_gap_minutes: 0)

    expect { described_class.check!(account, now) }.not_to raise_error
  end

  it "defaults to 60 minutes" do
    expect(described_class.minutes_for(account)).to eq(60)
  end
end
