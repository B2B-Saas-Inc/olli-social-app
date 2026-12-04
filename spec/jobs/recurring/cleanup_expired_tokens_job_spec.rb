# frozen_string_literal: true

require "rails_helper"

RSpec.describe Recurring::CleanupExpiredTokensJob do
  let(:workspace) { create(:workspace) }

  def invitation(email, created_at:, expires_at:, **attributes)
    WorkspaceInvitation.create!(workspace: workspace, inviter: workspace.owner, email: email,
                                created_at: created_at, expires_at: expires_at, **attributes)
  end

  def page_view(visitor_id, created_at:)
    PageView.create!(workspace: workspace, pixel_id: "px_test", visitor_id: visitor_id,
                     url: "https://example.com", created_at: created_at)
  end

  it "is scheduled in production" do
    entries = Rails.application.config_for(:recurring, env: "production")
    tasks = entries.map { |key, options| SolidQueue::RecurringTask.from_configuration(key.to_s, **options) }
    task = tasks.find { |candidate| candidate.class_name == described_class.name }

    expect(task).to have_attributes(schedule: "at 3am every day", queue_name: "default")
    expect(task).to be_valid
  end

  it "deletes denylist entries only once their token has expired" do
    JwtDenylist.create!(jti: "expired", exp: 1.minute.ago)
    JwtDenylist.create!(jti: "live", exp: 1.minute.from_now)

    described_class.perform_now

    expect(JwtDenylist.pluck(:jti)).to eq(["live"])
  end

  it "deletes expired invitations created more than 30 days ago" do
    invitation("old@example.com", created_at: 31.days.ago, expires_at: 24.days.ago)
    invitation("old-open@example.com", created_at: 31.days.ago, expires_at: 1.day.from_now)
    invitation("recent@example.com", created_at: 29.days.ago, expires_at: 22.days.ago)

    described_class.perform_now

    expect(WorkspaceInvitation.pluck(:email)).to contain_exactly("old-open@example.com", "recent@example.com")
  end

  it "deletes page views more than 90 days old" do
    page_view("old", created_at: 91.days.ago)
    page_view("recent", created_at: 89.days.ago)

    described_class.perform_now

    expect(PageView.pluck(:visitor_id)).to eq(["recent"])
  end

  it "logs how many rows each step removed" do
    JwtDenylist.create!(jti: "expired", exp: 1.minute.ago)
    invitation("old@example.com", created_at: 31.days.ago, expires_at: 24.days.ago)
    2.times { |n| page_view("old#{n}", created_at: 91.days.ago) }
    allow(Rails.logger).to receive(:info).and_call_original

    described_class.perform_now

    expect(Rails.logger).to have_received(:info).with(
      "[Cleanup] Removed: 1 JWT denylist entries, 1 expired invitations, 2 stale page views"
    )
  end
end
