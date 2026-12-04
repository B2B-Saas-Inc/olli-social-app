# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261204230000_set_plan_limits_to_published_pricing")

# Production's plans hold the old limits, and a deploy does not re-run the seeds.
RSpec.describe SetPlanLimitsToPublishedPricing do
  def plan(slug, limits)
    SubscriptionPlan.create!(name: slug.titleize, slug: slug, price_per_user_cents: 0, features: [],
                             limits: limits)
  end

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  let!(:free) { plan("free", "members" => 3, "campaigns" => 5, "ai_generations" => 50, "storage_mb" => 500, "drafts" => 50) }
  let!(:team) { plan("team", "members" => 10, "campaigns" => 50, "ai_generations" => 2000, "storage_mb" => 5000) }
  let!(:custom) { plan("custom", "members" => 999, "campaigns" => 999, "ai_generations" => 999, "storage_mb" => 50_000) }
  let!(:other) { plan("partner", "members" => 8) }

  it "writes the published limits and keeps the others" do
    migrate(:up)

    expect(free.reload.limits)
      .to eq("members" => 1, "campaigns" => 1, "ai_generations" => 100, "storage_mb" => 1000, "drafts" => 50)
    expect(team.reload.limits)
      .to eq("members" => 3, "campaigns" => 5, "ai_generations" => 5000, "storage_mb" => 25_000)
    expect(custom.reload.limits)
      .to eq("members" => -1, "campaigns" => -1, "ai_generations" => -1, "storage_mb" => 50_000)
    expect(other.reload.limits).to eq("members" => 8)
  end

  it "restores the previous limits on rollback" do
    before = [free, team, custom].map(&:limits)

    migrate(:up)
    migrate(:down)

    expect([free, team, custom].map { |record| record.reload.limits }).to eq(before)
  end
end
