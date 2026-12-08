# frozen_string_literal: true

# X needs the Team plan (PlanFeatureService enforces it). The feature list
# stored on a plan is what Billing shows, so name X on the plans that have it.
class ListXPublishingOnPaidPlans < ActiveRecord::Migration[8.1]
  PLANS = %w[team custom].freeze

  def up
    execute(<<~SQL.squish)
      UPDATE subscription_plans
      SET features = features || '["x_publishing"]'::jsonb, updated_at = NOW()
      WHERE slug IN (#{PLANS.map { |slug| connection.quote(slug) }.join(", ")})
        AND jsonb_typeof(features) = 'array' AND NOT features ? 'x_publishing'
    SQL
  end

  def down
    execute(<<~SQL.squish)
      UPDATE subscription_plans
      SET features = features - 'x_publishing', updated_at = NOW()
      WHERE jsonb_typeof(features) = 'array'
    SQL
  end
end
