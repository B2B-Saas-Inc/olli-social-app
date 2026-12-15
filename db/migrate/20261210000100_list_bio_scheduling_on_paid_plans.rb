# frozen_string_literal: true

# Scheduled and expiring Link in bio links need the Team plan (PlanFeatureService
# enforces it). The feature list stored on a plan is what Billing shows.
class ListBioSchedulingOnPaidPlans < ActiveRecord::Migration[8.1]
  PLANS = %w[team custom].freeze

  def up
    execute(<<~SQL.squish)
      UPDATE subscription_plans
      SET features = features || '["bio_scheduling"]'::jsonb, updated_at = NOW()
      WHERE slug IN (#{PLANS.map { |slug| connection.quote(slug) }.join(", ")})
        AND jsonb_typeof(features) = 'array' AND NOT features ? 'bio_scheduling'
    SQL
  end

  def down
    execute(<<~SQL.squish)
      UPDATE subscription_plans
      SET features = features - 'bio_scheduling', updated_at = NOW()
      WHERE jsonb_typeof(features) = 'array'
    SQL
  end
end
