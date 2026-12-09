# frozen_string_literal: true

# Free plan posts end with "Posted via Olli Social" (Social::Signoff). The feature list
# stored on a plan is what Billing shows, so name the line's removal on paid plans.
class ListRemoveOlliSignoffOnPaidPlans < ActiveRecord::Migration[8.1]
  PLANS = %w[team custom].freeze

  def up
    execute(<<~SQL.squish)
      UPDATE subscription_plans
      SET features = features || '["remove_olli_signoff"]'::jsonb, updated_at = NOW()
      WHERE slug IN (#{PLANS.map { |slug| connection.quote(slug) }.join(", ")})
        AND jsonb_typeof(features) = 'array' AND NOT features ? 'remove_olli_signoff'
    SQL
  end

  def down
    execute(<<~SQL.squish)
      UPDATE subscription_plans
      SET features = features - 'remove_olli_signoff', updated_at = NOW()
      WHERE jsonb_typeof(features) = 'array'
    SQL
  end
end
