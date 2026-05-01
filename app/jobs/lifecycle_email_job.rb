# frozen_string_literal: true

class LifecycleEmailJob < ApplicationJob
  queue_as :mailers
  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  VALID_EVENTS = %w[
    user.registered
    user.confirmed
    onboarding.tip_1
    onboarding.tip_2
    onboarding.tip_3
  ].freeze

  def perform(event:, user_id:)
    unless VALID_EVENTS.include?(event)
      Rails.logger.warn("[LifecycleEmail] Unknown event: #{event}")
      return
    end

    user = User.find(user_id)

    case event
    when "user.registered"
      LifecycleMailer.welcome(user).deliver_now
    when "user.confirmed"
      # Schedule first onboarding tip for 24 hours later
      LifecycleEmailJob.set(wait: 24.hours).perform_later(
        event: "onboarding.tip_1",
        user_id: user.id
      )
    when "onboarding.tip_1"
      return if user_completed_onboarding?(user)

      LifecycleMailer.onboarding_tips(user, 1).deliver_now

      # Schedule next tip
      LifecycleEmailJob.set(wait: 3.days).perform_later(
        event: "onboarding.tip_2",
        user_id: user.id
      )
    when "onboarding.tip_2"
      return if user_completed_onboarding?(user)

      LifecycleMailer.onboarding_tips(user, 2).deliver_now

      # Schedule next tip
      LifecycleEmailJob.set(wait: 3.days).perform_later(
        event: "onboarding.tip_3",
        user_id: user.id
      )
    when "onboarding.tip_3"
      return if user_completed_onboarding?(user)

      LifecycleMailer.onboarding_tips(user, 3).deliver_now
    end
  rescue ActiveRecord::RecordNotFound
    Rails.logger.warn("[LifecycleEmail] User #{user_id} not found, skipping #{event}")
  end

  private

  def user_completed_onboarding?(user)
    # Consider onboarding complete if user has connected an integration
    # or has created at least one workspace with members
    workspace = user.workspaces.first
    return false unless workspace

    workspace.integrations.active_integrations.any? ||
      workspace.workspace_memberships.where(status: :active).count > 1
  end
end
