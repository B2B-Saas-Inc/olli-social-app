# frozen_string_literal: true

# Brings the seats Stripe bills down to the seats a workspace holds, after a
# member leaves or is deactivated, or an invitation is revoked or expires. It
# never goes below the seats the plan includes. Only a subscription Stripe
# bills per seat, paid up or in its trial, is changed; seats bought through an
# import are added the same way, under the same workspace lock.
class ReleaseSeatsJob < ApplicationJob
  queue_as :default

  retry_on StripeIntegration::BillingService::BillingError, wait: :polynomially_longer, attempts: 5

  def perform(workspace_id)
    workspace = Workspace.find_by(id: workspace_id)
    return if workspace.nil?

    workspace.with_lock("FOR NO KEY UPDATE") do
      seats = MemberImport::Seats.new(workspace, adding: 0)
      next unless seats.purchasable?

      quantity = [seats.held, seats.included, 1].max
      next if quantity >= workspace.workspace_subscription.user_count

      StripeIntegration::BillingService.new(workspace).release_seats!(quantity: quantity)
    end
  end
end
