# frozen_string_literal: true

# Short links on a workspace's own domain need the Team plan (PlanFeatureService
# enforces it). The feature list stored on a plan is what Billing shows.
class ListBrandedShortLinksOnPaidPlans < ActiveRecord::Migration[8.1]
  PLANS = %w[team custom].freeze

  def up
    execute(<<~SQL.squish)
      UPDATE subscription_plans
      SET features = features || '["branded_short_links"]'::jsonb, updated_at = NOW()
      WHERE slug IN (#{PLANS.map { |slug| connection.quote(slug) }.join(", ")})
        AND jsonb_typeof(features) = 'array' AND NOT features ? 'branded_short_links'
    SQL
  end

  def down
    execute(<<~SQL.squish)
      UPDATE subscription_plans
      SET features = features - 'branded_short_links', updated_at = NOW()
      WHERE jsonb_typeof(features) = 'array'
    SQL
  end
end
