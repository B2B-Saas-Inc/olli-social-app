# frozen_string_literal: true

# The redesign's product events (spec 17). Each one carries workspace_id, the
# person's role and the workspace's plan, so PostHog can split any of them the
# same way the browser's events are split. Never raises.
class ProductEvent
  def self.capture(event, user:, workspace:, properties: {})
    return if user.nil? || workspace.nil?

    PosthogService.capture(distinct_id: user.id, event: event,
                           properties: properties.merge(context(user, workspace)))
  rescue StandardError => e
    Rails.logger.warn("[PostHog] Failed to build '#{event}': #{e.message}")
  end

  def self.context(user, workspace)
    role = user.role_in(workspace)&.to_s || (user.superadmin? ? "superadmin" : nil)
    { workspace_id: workspace.id, role: role, plan: workspace.current_plan&.name || "free" }
  end
end
