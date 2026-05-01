# frozen_string_literal: true

class BillingMailer < ApplicationMailer
  def payment_failed(workspace)
    @workspace = workspace
    @owner = workspace.owner
    @billing_url = "#{frontend_url}/workspaces/#{workspace.slug}/settings/billing"

    mail(
      to: @owner.email,
      subject: "Payment failed for #{@workspace.name}"
    )
  end

  def trial_ending(workspace, trial_end_date = nil)
    @workspace = workspace
    @owner = workspace.owner
    @trial_end_date = trial_end_date || workspace.workspace_subscription&.trial_ends_at
    @billing_url = "#{frontend_url}/workspaces/#{workspace.slug}/settings/billing"

    mail(
      to: @owner.email,
      subject: "Your olli trial ends soon"
    )
  end

  def subscription_canceled(workspace)
    @workspace = workspace
    @owner = workspace.owner
    @billing_url = "#{frontend_url}/workspaces/#{workspace.slug}/settings/billing"

    mail(
      to: @owner.email,
      subject: "Your olli subscription has been canceled"
    )
  end
end
