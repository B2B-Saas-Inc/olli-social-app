# frozen_string_literal: true

module StripeIntegration
  class WebhookService
    def initialize
      @billing_service = nil
    end

    def process(event_id:, event_type:, data:)
      Rails.logger.info("[StripeWebhook] Processing event: #{event_type} (#{event_id})")

      # Issue #4 — Webhook idempotency: skip events we have already processed
      return :already_processed if BillingEvent.exists?(stripe_event_id: event_id)

      case event_type
      when "customer.subscription.created"
        handle_subscription_created(data)
      when "customer.subscription.updated", "customer.subscription.paused", "customer.subscription.resumed"
        handle_subscription_updated(data)
      when "customer.subscription.deleted"
        handle_subscription_deleted(data)
      when "invoice.payment_succeeded"
        handle_payment_succeeded(data)
      when "invoice.payment_failed"
        handle_payment_failed(data)
      when "customer.subscription.trial_will_end"
        handle_trial_will_end(data)
      when "checkout.session.completed"
        handle_checkout_completed(data)
      else
        Rails.logger.info("[StripeWebhook] Unhandled event type: #{event_type}")
      end
    end

    private

    def handle_subscription_created(data)
      result = billing_service_for(data).sync_subscription(data)
      sync_posthog_after_subscription_change(result) if result
    end

    def handle_subscription_updated(data)
      result = billing_service_for(data).sync_subscription(data)
      sync_posthog_after_subscription_change(result) if result
    end

    def handle_subscription_deleted(data)
      result = billing_service_for(data).cancel_subscription(data)
      sync_posthog_after_subscription_change(result) if result
    end

    def handle_payment_succeeded(data)
      workspace = find_workspace_by_customer(data["customer"])
      return unless workspace

      invoice = workspace.invoices.find_or_initialize_by(stripe_invoice_id: data["id"])

      invoice.assign_attributes(
        amount_cents: data["amount_paid"] || 0,
        status: :paid,
        paid_at: data["status_transitions"]&.dig("paid_at") ? Time.at(data["status_transitions"]["paid_at"]) : Time.current,
        period_start: data["period_start"] ? Time.at(data["period_start"]) : nil,
        period_end: data["period_end"] ? Time.at(data["period_end"]) : nil,
        invoice_url: data["hosted_invoice_url"]
      )

      invoice.save!

      log_billing_event(workspace, "invoice.paid", {
                          stripe_invoice_id: data["id"],
                          amount_cents: data["amount_paid"]
                        })
    end

    def handle_payment_failed(data)
      workspace = find_workspace_by_customer(data["customer"])
      return unless workspace

      invoice = workspace.invoices.find_or_initialize_by(stripe_invoice_id: data["id"])

      invoice.assign_attributes(
        amount_cents: data["amount_due"] || 0,
        status: :open,
        period_start: data["period_start"] ? Time.at(data["period_start"]) : nil,
        period_end: data["period_end"] ? Time.at(data["period_end"]) : nil,
        invoice_url: data["hosted_invoice_url"]
      )

      invoice.save!

      mark_past_due(workspace.workspace_subscription, invoice_subscription_id(data)) unless pending_update_invoice?(data)

      log_billing_event(workspace, "invoice.payment_failed", {
                          stripe_invoice_id: data["id"],
                          amount_cents: data["amount_due"]
                        })

      # Send payment failed email
      BillingMailer.payment_failed(workspace).deliver_later

      # Create in-app + Slack notification for workspace admins
      NotificationService.new(workspace: workspace).notify_admins(
        notification_type: "billing_alert",
        title: "Payment Failed",
        body: "Your recent payment of $#{(data["amount_due"] || 0) / 100.0} failed. Please update your payment method.",
        metadata: { stripe_invoice_id: data["id"], invoice_url: data["hosted_invoice_url"] }
      )
    end

    # Only the subscription the record is linked to can make it past due. A
    # one-off invoice, or one for another subscription of the same customer (a
    # first payment that failed, a replaced subscription), says nothing about it.
    # And since past due grants access, it would give an expired trial back.
    def mark_past_due(subscription, invoiced_subscription_id)
      return unless subscription && invoiced_subscription_id.present?
      return unless invoiced_subscription_id == subscription.stripe_subscription_id

      # Issue #36 — Only mark past_due if subscription is in a state that can transition
      subscription.update!(status: :past_due) if %w[active trialing].include?(subscription.status)
    end

    # An invoice for a mid-period change, such as seats bought with a member
    # import, says nothing about the subscription when it goes unpaid. Seats
    # are bought with payment_behavior pending_if_incomplete, which leaves the
    # subscription active and discards the change. Any change that does make
    # it past due is synced from its customer.subscription.updated event.
    # https://docs.stripe.com/billing/subscriptions/pending-updates
    def pending_update_invoice?(data)
      data["billing_reason"] == "subscription_update"
    end

    # The payload follows the webhook endpoint's API version, not the one in
    # config/initializers/stripe.rb. Invoices name their subscription in
    # `subscription` before 2025-03-31.basil and under `parent` from then on.
    # One-off and quote invoices name none.
    # https://docs.stripe.com/changelog/basil/2025-03-31/adds-new-parent-field-to-invoicing-objects
    def invoice_subscription_id(data)
      data["subscription"] || data.dig("parent", "subscription_details", "subscription")
    end

    def handle_trial_will_end(data)
      workspace = find_workspace_by_customer(data["customer"])
      return unless workspace

      trial_end = data["trial_end"] ? Time.at(data["trial_end"]) : nil

      log_billing_event(workspace, "trial.ending", {
                          stripe_subscription_id: data["id"],
                          trial_ends_at: trial_end
                        })

      # Send trial ending email
      BillingMailer.trial_ending(workspace, trial_end).deliver_later

      # Create in-app + Slack notification for workspace admins
      NotificationService.new(workspace: workspace).notify_admins(
        notification_type: "billing_alert",
        title: "Trial Ending Soon",
        body: "Your trial ends on #{trial_end&.strftime("%B %d, %Y")}. Add a payment method to continue using olli.",
        metadata: { trial_ends_at: trial_end, stripe_subscription_id: data["id"] }
      )
    end

    def handle_checkout_completed(data)
      workspace_id = data.dig("metadata", "workspace_id")
      return unless workspace_id

      workspace = Workspace.find_by(id: workspace_id)
      return unless workspace

      # If subscription was created through checkout, it will be handled by
      # customer.subscription.created webhook. Log the checkout completion.
      log_billing_event(workspace, "checkout.completed", {
                          session_id: data["id"],
                          subscription_id: data["subscription"],
                          customer_id: data["customer"]
                        })

      # Ensure customer ID is stored
      subscription = workspace.workspace_subscription
      return unless subscription && subscription.stripe_customer_id.blank? && data["customer"].present?

      subscription.update!(stripe_customer_id: data["customer"])
    end

    # Sync workspace plan data to PostHog for feature flag targeting,
    # and bust the PostHog flags cache so new flags take effect immediately.
    def sync_posthog_after_subscription_change(workspace_subscription)
      workspace = workspace_subscription.workspace
      return unless workspace

      # Bust the PostHog flags cache so updated plan flags take effect immediately
      Rails.cache.delete("posthog_flags_#{workspace.id}")

      # Sync plan data to PostHog for flag targeting
      begin
        if defined?(PosthogService)
          PosthogService.group_identify(
            workspace.id,
            {
              plan_slug: workspace_subscription.subscription_plan&.slug,
              subscription_status: workspace_subscription.status,
              member_count: workspace.active_member_count
            }
          )
        end
      rescue StandardError => e
        Rails.logger.warn("[WebhookService] PostHog group sync failed: #{e.message}")
        # Non-fatal -- don't let PostHog failure break webhook processing
      end
    end

    def find_workspace_by_customer(customer_id)
      return nil unless customer_id

      subscription = WorkspaceSubscription.find_by(stripe_customer_id: customer_id)
      subscription&.workspace
    end

    def billing_service_for(data)
      workspace = find_workspace_by_customer(data["customer"])

      if workspace
        ::StripeIntegration::BillingService.new(workspace)
      else
        # Create a minimal service for syncing
        NullBillingService.new(data)
      end
    end

    # Issue #24 — Schema column is `payload`, not `data`
    # Issue #23 — Log + report errors instead of silently swallowing them
    def log_billing_event(workspace, event_type, payload_data)
      workspace.billing_events.create!(
        event_type: event_type,
        payload: payload_data
      )
    rescue StandardError => e
      Rails.logger.error("[StripeWebhook] Failed to log billing event: #{e.message}")
      Rails.error.report(e, handled: true)
    end

    # Handles case where workspace cannot be found from customer ID
    class NullBillingService
      def initialize(data)
        @data = data
      end

      def sync_subscription(data)
        Rails.logger.warn("[StripeWebhook] Cannot sync subscription - no workspace found for customer #{data["customer"]}")
        nil
      end

      def cancel_subscription(data)
        Rails.logger.warn("[StripeWebhook] Cannot cancel subscription - no workspace found for customer #{data["customer"]}")
        nil
      end
    end
  end
end
