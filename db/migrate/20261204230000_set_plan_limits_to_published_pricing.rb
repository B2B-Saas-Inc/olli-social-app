# frozen_string_literal: true

# The app now enforces the limits stored on the plans, and a deploy does not
# re-run the seeds. These are the pricing page's numbers; -1 is unlimited.
class SetPlanLimitsToPublishedPricing < ActiveRecord::Migration[8.1]
  PUBLISHED = {
    "free" => { members: 1, campaigns: 1, ai_generations: 100, storage_mb: 1000 },
    "team" => { members: 3, campaigns: 5, ai_generations: 5000, storage_mb: 25_000 },
    "custom" => { members: -1, campaigns: -1, ai_generations: -1 }
  }.freeze

  PREVIOUS = {
    "free" => { members: 3, campaigns: 5, ai_generations: 50, storage_mb: 500 },
    "team" => { members: 10, campaigns: 50, ai_generations: 2000, storage_mb: 5000 },
    "custom" => { members: 999, campaigns: 999, ai_generations: 999 }
  }.freeze

  def up
    merge_limits(PUBLISHED)
  end

  def down
    merge_limits(PREVIOUS)
  end

  private

  # Merged into each plan's limits, so the keys not named here are kept.
  def merge_limits(plans)
    plans.each do |slug, limits|
      execute(<<~SQL.squish)
        UPDATE subscription_plans
        SET limits = limits || #{connection.quote(limits.to_json)}::jsonb, updated_at = NOW()
        WHERE slug = #{connection.quote(slug)}
      SQL
    end
  end
end
