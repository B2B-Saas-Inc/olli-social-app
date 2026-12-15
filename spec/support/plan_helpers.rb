# frozen_string_literal: true

# Plans with the limits the pricing page publishes, and a way to put a workspace
# on one.
module PlanHelpers
  PUBLISHED_PLANS = {
    "free" => { price: 0, limits: { "members" => 1, "campaigns" => 1, "ai_generations" => 100 } },
    "team" => { price: 9900, limits: { "members" => 3, "campaigns" => 5, "ai_generations" => 5000 } },
    "custom" => { price: 0, limits: { "members" => -1, "campaigns" => -1, "ai_generations" => -1 } }
  }.freeze

  def plan_for(slug)
    SubscriptionPlan.find_or_create_by!(slug: slug) do |plan|
      published = PUBLISHED_PLANS.fetch(slug)
      plan.name = slug.titleize
      plan.price_per_user_cents = published[:price]
      plan.features = []
      plan.limits = published[:limits]
      plan.active = true
    end
  end

  def put_on_plan(workspace, slug, **attributes)
    WorkspaceSubscription.create!({ workspace: workspace, subscription_plan: plan_for(slug), status: :active,
                                    user_count: 1, price_per_user_cents: 0 }.merge(attributes))
  end

  def log_ai_requests(workspace, count, at: Time.current)
    row = { workspace_id: workspace.id, user_id: workspace.owner_id, model_name: "test-model",
            feature: "generate_post", input_tokens: 1, output_tokens: 1, cost_cents: 0,
            created_at: at }
    AiUsageLog.insert_all!(Array.new(count) { row })
  end
end

RSpec.configure { |config| config.include PlanHelpers }

# For specs about X itself rather than the plan that includes it: X needs the
# Team plan, and most test workspaces have none.
RSpec.configure do |config|
  config.before(:each, :x_on_plan) do
    allow(Social::XAccess).to receive(:allowed?).and_return(true)
  end

  # For specs about the exact text a network receives, not the Free plan line.
  config.before(:each, :without_signoff) do
    allow(Social::Signoff).to receive(:required?).and_return(false)
  end
end
