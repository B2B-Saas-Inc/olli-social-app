# frozen_string_literal: true

module StripeIntegration
  class BillingService
    class BillingError < StandardError; end
    # The charge for added seats did not go through, so none were added.
    class SeatPaymentFailed < BillingError; end

    # How long a trial lasts. The web app's trial button promises this.
    TRIAL_DAYS = 14

    # Stripe subscription statuses that bill, or are still owed an invoice. The
    # others (canceled, incomplete, incomplete_expired, paused) can be replaced
    # by a new checkout.
    # https://docs.stripe.com/api/subscriptions/object
    RUNNING_STATUSES = %w[trialing active past_due unpaid].freeze

    def initialize(workspace)
      @workspace = workspace
    end

    # Create or retrieve Stripe customer
    def ensure_customer
      # Open Checkout pages are found by customer, so two requests at once must
      # not each make one.
      linked_customer_id || with_workspace_lock { linked_customer_id || create_customer }
    end

    # Create a Stripe Checkout Session for a new subscription
    def create_checkout_session(price_id:, success_url:, cancel_url:)
      customer_id = ensure_customer

      # Issue #34 — Build success_url with proper URI handling instead of string concatenation
      uri = URI.parse(success_url)
      existing_params = URI.decode_www_form(uri.query || "")
      existing_params << ["session_id", "{CHECKOUT_SESSION_ID}"]
      uri.query = URI.encode_www_form(existing_params)
      safe_success_url = uri.to_s

      # One at a time, so that two requests cannot each leave a page open.
      with_workspace_lock do
        expire_open_checkout_pages(customer_id)

        # Checkout only adds a subscription: one still running would be billed
        # beside the new one. Changing plan or paying what is owed is the portal's.
        # Asked once no page is left open, so that one just paid is seen.
        if running_subscription_in_stripe?(customer_id)
          raise BillingError, "This workspace already has a subscription. Use the billing portal to change it."
        end

        ::Stripe::Checkout::Session.create(
          customer: customer_id,
          mode: "subscription",
          payment_method_types: ["card"],
          line_items: [
            {
              price: price_id,
              quantity: [@workspace.active_member_count, 1].max
            }
          ],
          success_url: safe_success_url,
          cancel_url: cancel_url,
          subscription_data: {
            metadata: {
              workspace_id: @workspace.id
            }
          },
          metadata: {
            workspace_id: @workspace.id
          },
          allow_promotion_codes: true
        )
      end
    rescue ::Stripe::StripeError => e
      raise BillingError, e.message
    end

    # Create a Stripe Customer Portal session with subscription management enabled
    def create_portal_session(return_url:)
      customer_id = ensure_customer

      config_id = portal_configuration_id
      params = { customer: customer_id, return_url: return_url }
      params[:configuration] = config_id if config_id

      ::Stripe::BillingPortal::Session.create(params)
    rescue ::Stripe::StripeError => e
      raise BillingError, e.message
    end

    # Start the workspace's one trial of a paid plan
    def start_trial(plan:, price_id: plan.stripe_price_id)
      ensure_customer

      # Locked so two requests at once cannot both find that there has been no
      # trial, and no checkout can open a page while this one is starting.
      with_workspace_lock do
        subscription = @workspace.workspace_subscription
        customer_id = subscription.stripe_customer_id
        linked_id = subscription.stripe_subscription_id.presence
        # A webhook links a record that gives no access to a new subscription
        # before it is paid. So one stored as incomplete may never have started.
        used = linked_id.present? && !subscription.status_incomplete?

        # A page left open could be paid beside the trial. Closed before Stripe
        # is asked what it holds, so that one just paid is seen.
        expire_open_checkout_pages(customer_id) unless used

        raise BillingError, "This workspace already has or has had a subscription" if used || subscribed_in_stripe?(customer_id, linked_id)

        stripe_sub = ::Stripe::Subscription.create(
          customer: customer_id,
          items: [
            { price: price_id, quantity: [@workspace.active_member_count, 1].max }
          ],
          trial_period_days: TRIAL_DAYS,
          # No card is asked for, so a trial that ends without one is canceled
          # rather than invoiced, which would leave it past due with access.
          # https://docs.stripe.com/billing/subscriptions/trials/free-trials
          trial_settings: { end_behavior: { missing_payment_method: "cancel" } },
          payment_settings: { save_default_payment_method: "on_subscription" },
          metadata: {
            workspace_id: @workspace.id
          }
        )

        subscription.update!(
          subscription_plan: plan,
          billing_interval: plan.interval_for(price_id),
          stripe_subscription_id: stripe_sub.id,
          status: :trialing,
          trial_ends_at: Time.at(stripe_sub.trial_end),
          current_period_start: Time.at(stripe_sub.current_period_start),
          current_period_end: Time.at(stripe_sub.current_period_end),
          user_count: @workspace.active_member_count,
          price_per_user_cents: plan.price_per_user_cents
        )

        subscription
      end
    rescue ::Stripe::StripeError => e
      raise BillingError, e.message
    end

    # Sync subscription state from Stripe webhook data
    def sync_subscription(stripe_subscription_data)
      stripe_sub_id = stripe_subscription_data["id"]
      customer_id = stripe_subscription_data["customer"]
      status = stripe_subscription_data["status"]

      linked = WorkspaceSubscription.find_by(stripe_subscription_id: stripe_sub_id)
      subscription = linked || WorkspaceSubscription.find_by(stripe_customer_id: customer_id)

      unless subscription
        Rails.logger.warn("[StripeBilling] No workspace subscription found for #{stripe_sub_id} / #{customer_id}")
        return nil
      end

      # Issue #7 — Skip sync when workspace has a manual billing override
      return if subscription.manual_override?

      new_status = map_stripe_status(status)

      if linked.nil? && would_revoke_access?(subscription, new_status)
        Rails.logger.warn("[StripeBilling] Ignoring #{stripe_sub_id} (#{status}): workspace " \
                          "#{subscription.workspace_id} has access that this subscription did not give it")
        return nil
      end

      price_id = stripe_subscription_data.dig("items", "data", 0, "price", "id") ||
                 stripe_subscription_data.dig("items", "data", 0, "plan", "id")

      plan = find_plan_for_price(price_id) if price_id

      attrs = {
        stripe_subscription_id: stripe_sub_id,
        status: new_status,
        cancel_at_period_end: stripe_subscription_data["cancel_at_period_end"] || false,
        **billing_period(stripe_subscription_data)
      }

      attrs[:subscription_plan] = plan if plan
      interval = stripe_subscription_data.dig("items", "data", 0, "price", "recurring", "interval") ||
                 plan&.interval_for(price_id)
      attrs[:billing_interval] = interval if interval
      attrs[:trial_ends_at] = safe_time(stripe_subscription_data["trial_end"]) if stripe_subscription_data["trial_end"]

      quantity = stripe_subscription_data.dig("items", "data", 0, "quantity")
      attrs[:user_count] = quantity if quantity

      subscription.update!(attrs)

      log_billing_event(subscription.workspace, "subscription.synced", {
                          stripe_subscription_id: stripe_sub_id,
                          status: status
                        })

      subscription
    end

    # Handle subscription deletion
    def cancel_subscription(stripe_subscription_data)
      subscription = sync_subscription(stripe_subscription_data)
      return unless subscription

      subscription.update!(status: :canceled)

      log_billing_event(subscription.workspace, "subscription.canceled", {
                          stripe_subscription_id: stripe_subscription_data["id"]
                        })

      # Send cancellation email
      BillingMailer.subscription_canceled(subscription.workspace).deliver_later

      subscription
    end

    # Update a workspace subscription from the admin panel.
    #
    # Handles plan changes, manual overrides, user count updates, and
    # optionally syncs the change to Stripe. This centralises all Stripe
    # subscription mutation logic so that controllers never call Stripe
    # directly (see MEDIUM-3 in the audit report).
    #
    # @param plan [SubscriptionPlan] the new plan to apply
    # @param user_count [Integer, nil] optional seat count override
    # @param sync_to_stripe [Boolean] whether to push the change to Stripe
    # @param manual_override [Boolean] whether this is a manual billing override
    # @return [WorkspaceSubscription] the updated subscription record
    # @raise [BillingError] if the Stripe sync fails
    def admin_update_subscription(plan:, user_count: nil, sync_to_stripe: true, manual_override: false)
      subscription = @workspace.workspace_subscription || @workspace.build_workspace_subscription(
        status: :active,
        user_count: user_count || @workspace.workspace_memberships.where(status: :active).count,
        price_per_user_cents: plan.price_per_user_cents
      )

      update_attrs = {
        subscription_plan: plan,
        manual_override: manual_override,
        price_per_user_cents: plan.price_per_user_cents
      }
      update_attrs[:user_count] = user_count if user_count

      subscription.update!(update_attrs)

      # Sync to Stripe if the subscription has an existing Stripe record
      sync_admin_subscription_to_stripe(subscription, plan) if sync_to_stripe && subscription.stripe_subscription_id.present?

      subscription
    rescue ::Stripe::StripeError => e
      raise BillingError, "Stripe sync failed: #{e.message}"
    end

    # What raising the subscription to +quantity+ seats costs, as Stripe works it
    # out: one preview of the invoice the change would send now, with the unused
    # part of the current amount credited and the new amount charged for the
    # rest of the period, and one of the next regular invoice at the new
    # quantity. Both read the same proration date, which #buy_seats! must be
    # given so that the charge matches what was shown.
    #
    # Returns nil when Stripe already bills that many seats: the local count,
    # which webhooks keep, was behind and is brought up to date.
    # https://docs.stripe.com/billing/subscriptions/prorations#preview-proration
    def preview_seats(quantity:, proration_date:)
      stripe_sub = retrieve_subscription
      item = stripe_sub.items.data.first
      return record_billed_seats(item.quantity) if item.quantity >= quantity

      change = { items: [{ id: item.id, quantity: quantity }] }

      now = ::Stripe::Invoice.create_preview(
        customer: stripe_sub.customer, subscription: stripe_sub.id,
        subscription_details: change.merge(proration_behavior: "always_invoice", proration_date: proration_date)
      )
      renewal = ::Stripe::Invoice.create_preview(
        customer: stripe_sub.customer, subscription: stripe_sub.id,
        subscription_details: change.merge(proration_behavior: "none")
      )
      prorations = now.lines.data.select { |line| proration_line?(line) }

      {
        current_quantity: item.quantity,
        currency: now.currency,
        interval: item.price.recurring&.interval,
        seat_price_cents: seat_price_cents(item.price.id, quantity),
        credit_cents: prorations.sum { |line| [line.amount, 0].min }.abs,
        charge_cents: prorations.sum { |line| [line.amount, 0].max },
        due_today_cents: now.amount_due,
        new_total_cents: renewal.total,
        renews_at: (renewal.next_payment_attempt || renewal.period_end)&.then { |at| Time.zone.at(at) }
      }
    rescue ::Stripe::StripeError => e
      raise BillingError, e.message
    end

    # Raises the subscription to +quantity+ seats and invoices the difference
    # at once. With pending_if_incomplete Stripe keeps the change pending until
    # that invoice is paid, so seats are never added without payment. A charge
    # that does not go through leaves a pending update, whose invoice is voided
    # here so it cannot be paid later. Like #preview_seats, does nothing when
    # Stripe already bills that many.
    # https://docs.stripe.com/billing/subscriptions/pending-updates
    def buy_seats!(quantity:, proration_date:)
      stripe_sub = retrieve_subscription
      item = stripe_sub.items.data.first
      return record_billed_seats(item.quantity) if item.quantity >= quantity

      updated = ::Stripe::Subscription.update(
        stripe_sub.id,
        items: [{ id: item.id, quantity: quantity }],
        proration_behavior: "always_invoice",
        proration_date: proration_date,
        payment_behavior: "pending_if_incomplete"
      )

      if updated.pending_update
        void_invoice(updated.latest_invoice)
        raise SeatPaymentFailed, "The card on file was not charged, so no seats or invitations were added. " \
                                 "Update the payment method in Billing, then try again."
      end

      @workspace.workspace_subscription.update!(user_count: quantity)
      log_billing_event(@workspace, "seats.purchased", { stripe_subscription_id: stripe_sub.id,
                                                         from: item.quantity, to: quantity })
    rescue ::Stripe::StripeError => e
      raise BillingError, e.message
    end

    # Lowers the subscription to +quantity+ seats after people leave. Stripe
    # credits the unused part of the dropped seats to the next invoice, so
    # nothing is charged or refunded now. Does nothing when Stripe already
    # bills that many or fewer.
    # https://docs.stripe.com/billing/subscriptions/prorations
    def release_seats!(quantity:)
      stripe_sub = retrieve_subscription
      item = stripe_sub.items.data.first
      return if item.quantity <= quantity

      ::Stripe::Subscription.update(stripe_sub.id, items: [{ id: item.id, quantity: quantity }],
                                                   proration_behavior: "create_prorations")
      @workspace.workspace_subscription.update!(user_count: quantity)
      log_billing_event(@workspace, "seats.released", { stripe_subscription_id: stripe_sub.id,
                                                        from: item.quantity, to: quantity })
    rescue ::Stripe::StripeError => e
      raise BillingError, e.message
    end

    private

    def record_billed_seats(quantity)
      subscription = @workspace.workspace_subscription
      subscription.update!(user_count: quantity) if quantity > subscription.user_count
      nil
    end

    def retrieve_subscription
      id = @workspace.workspace_subscription&.stripe_subscription_id
      raise BillingError, "This workspace has no Stripe subscription" if id.blank?

      ::Stripe::Subscription.retrieve(id)
    end

    # The invoice lines that a change of quantity adds. The flag sits on the
    # line before 2025-03-31.basil and under +parent+ from then on.
    # https://docs.stripe.com/changelog/basil/2025-03-31/adds-new-parent-field-to-invoicing-objects
    def proration_line?(line)
      data = line.to_hash
      data[:proration] || data.dig(:parent, :subscription_item_details, :proration) || false
    end

    # What one seat beyond those already billed costs at +quantity+ seats: the
    # Team price is tiered, so the tier that seat falls in decides.
    def seat_price_cents(price_id, quantity)
      seat_price = SeatPrice.for(price_id) or raise BillingError, "Stripe didn't return the seat price"
      seat_price.seat_cents(quantity)
    end

    def void_invoice(invoice_id)
      ::Stripe::Invoice.void_invoice(invoice_id) if invoice_id.present?
    rescue ::Stripe::StripeError => e
      Rails.logger.warn("[StripeBilling] Could not void seat invoice #{invoice_id}: #{e.message}")
      Rails.error.report(e, handled: true, context: { workspace_id: @workspace.id, invoice_id: invoice_id })
    end

    def linked_customer_id
      @workspace.workspace_subscription&.stripe_customer_id.presence
    end

    # Create the workspace's Stripe customer and record it
    def create_customer
      subscription = @workspace.workspace_subscription

      customer = ::Stripe::Customer.create(
        name: @workspace.name,
        email: @workspace.owner.email,
        metadata: {
          workspace_id: @workspace.id,
          workspace_slug: @workspace.slug
        }
      )

      if subscription
        subscription.update!(stripe_customer_id: customer.id)
      else
        plan = SubscriptionPlan.find_by(slug: "free") || SubscriptionPlan.active.free.first
        raise BillingError, "No free plan configured" unless plan

        @workspace.create_workspace_subscription!(
          subscription_plan: plan,
          stripe_customer_id: customer.id,
          status: :active,
          user_count: @workspace.active_member_count,
          price_per_user_cents: 0
        )
      end

      customer.id
    end

    # Holds the workspace's row, and rereads the workspace, until the block ends.
    # NO KEY lets rows that reference the workspace still be written.
    def with_workspace_lock(&)
      @workspace.with_lock("FOR NO KEY UPDATE", &)
    end

    # A Checkout page stays payable until it expires, and each one paid adds a
    # subscription. A page Stripe will not expire stops the caller: it may have
    # just been paid, or still be payable. On the next try an expired or paid
    # page is no longer open, and a paid one shows as a subscription.
    # The list has no filter for mode.
    # https://docs.stripe.com/api/checkout/sessions/list
    # https://docs.stripe.com/api/checkout/sessions/expire
    def expire_open_checkout_pages(customer_id)
      ::Stripe::Checkout::Session.list(customer: customer_id, status: "open", limit: 100)
                                 .auto_paging_each
                                 .select { |session| session.mode == "subscription" }
                                 .each { |session| ::Stripe::Checkout::Session.expire(session.id) }
    rescue ::Stripe::StripeError => e
      Rails.logger.warn("[StripeBilling] Could not close open checkout pages for workspace " \
                        "#{@workspace.id}: #{e.message}")
      raise BillingError, "Could not close earlier checkout pages, so nothing new was started. Try again."
    end

    # Whether the customer has a subscription or has had one. The local record can
    # lag Stripe: a lost response, a failed save, or a webhook that has not
    # arrived. An incomplete_expired one does not count: its first payment never
    # succeeded, so Stripe voided the invoice and billed nothing. An incomplete
    # one counts, as it can still be paid. The linked subscription must be among
    # those listed, or there is no telling what became of it.
    # https://docs.stripe.com/billing/subscriptions/overview#subscription-statuses
    # https://docs.stripe.com/api/subscriptions/list
    def subscribed_in_stripe?(customer_id, linked_id)
      held = ::Stripe::Subscription.list(customer: customer_id, status: "all", limit: 100)
                                   .auto_paging_each.to_a

      held.any? { |subscription| subscription.status != "incomplete_expired" } ||
        (linked_id.present? && held.none? { |subscription| subscription.id == linked_id })
    end

    # Asks Stripe, as the local record can lag it either way. The list leaves out
    # canceled subscriptions, and is read to the end.
    def running_subscription_in_stripe?(customer_id)
      ::Stripe::Subscription.list(customer: customer_id, limit: 100)
                            .auto_paging_each
                            .any? { |subscription| RUNNING_STATUSES.include?(subscription.status) }
    end

    # Push an admin subscription change to Stripe.
    #
    # For manual overrides, the Stripe subscription is cancelled at period end.
    # For standard plan changes, the subscription items are updated with prorations.
    #
    # @param subscription [WorkspaceSubscription]
    # @param plan [SubscriptionPlan]
    def sync_admin_subscription_to_stripe(subscription, plan)
      if subscription.manual_override?
        # Cancel Stripe subscription for manual-billed enterprise accounts
        ::Stripe::Subscription.update(
          subscription.stripe_subscription_id,
          { cancel_at_period_end: true }
        )
        subscription.update!(billing_type: :manual)
      elsif plan.price_id_for(subscription.billing_interval).present?
        # Update Stripe subscription to the new price with prorations
        stripe_sub = ::Stripe::Subscription.retrieve(subscription.stripe_subscription_id)
        ::Stripe::Subscription.update(subscription.stripe_subscription_id, {
                                        items: [{ id: stripe_sub.items.data.first.id,
                                                  price: plan.price_id_for(subscription.billing_interval) }],
                                        proration_behavior: "create_prorations"
                                      })
      end
    end

    # Issue #14 — Cache the portal configuration ID to avoid re-creating on every request
    def portal_configuration_id
      Rails.cache.fetch("stripe_portal_config_id", expires_in: 1.hour) do
        create_portal_configuration&.id
      end
    end

    def create_portal_configuration
      # Every price on sale, monthly and yearly, listed under the product Stripe
      # says it belongs to, so a customer can switch between a product's prices.
      # The custom plan's placeholder is not a price.
      price_ids = SubscriptionPlan.active.order(:price_per_user_cents).flat_map(&:price_ids)
                                  .reject { |id| id.start_with?("price_custom") }
      products = price_ids.group_by { |id| price_to_product(id) }.except(nil)
                          .map { |product, prices| { product: product, prices: prices } }

      return nil if products.empty?

      ::Stripe::BillingPortal::Configuration.create(
        business_profile: {
          headline: "Manage your Olli Social subscription"
        },
        features: {
          subscription_update: {
            enabled: true,
            default_allowed_updates: %w[price quantity],
            proration_behavior: "create_prorations",
            # Stripe's default ends a trial, and charges at once, on any change
            # made during it, such as adding a seat. Trials start without a card.
            # https://docs.stripe.com/customer-management
            trial_update_behavior: "continue_trial",
            products: products
          },
          subscription_cancel: { enabled: true },
          payment_method_update: { enabled: true },
          invoice_history: { enabled: true }
        }
      )
    rescue ::Stripe::StripeError => e
      Rails.logger.warn("[StripeBilling] Could not create portal config: #{e.message}")
      nil
    end

    def price_to_product(price_id)
      price = ::Stripe::Price.retrieve(price_id)
      price.product
    rescue ::Stripe::StripeError
      nil
    end

    def find_plan_for_price(price_id)
      case price_id
      when ENV.fetch("STRIPE_FREE_PRICE_ID", nil)
        SubscriptionPlan.find_by(slug: "free")
      when ENV.fetch("STRIPE_TEAM_PRICE_ID", nil)
        SubscriptionPlan.find_by(slug: "team")
      else
        SubscriptionPlan.sold_at(price_id).first
      end
    end

    # A subscription the workspace is not linked to, matched only by customer
    # id, may take over the record when it grants access or there is none to
    # lose. Otherwise an abandoned checkout, or the deletion of a replaced
    # subscription, would lock out a working workspace.
    def would_revoke_access?(subscription, new_status)
      return false if %i[active trialing].include?(new_status)

      subscription.grants_access?
    end

    # :active, :trialing and :past_due grant access (see
    # WorkspaceSubscription#grants_access?). Stripe says to revoke access on
    # `unpaid`, where retries are over, so it has a status of its own. `paused`
    # bills nothing until resumed, so it waits as :incomplete.
    # https://docs.stripe.com/billing/subscriptions/overview#subscription-statuses
    def map_stripe_status(status)
      case status
      when "active" then :active
      when "trialing" then :trialing
      when "past_due" then :past_due
      when "unpaid" then :unpaid
      when "canceled" then :canceled
      when "incomplete", "incomplete_expired", "paused" then :incomplete
      else
        report_unknown_status(status)
        :incomplete
      end
    end

    def report_unknown_status(status)
      error = BillingError.new("Unknown Stripe subscription status: #{status.inspect}")
      Rails.logger.error("[StripeBilling] #{error.message}")
      Rails.error.report(error, handled: true, context: { workspace_id: @workspace.id })
    end

    def safe_time(timestamp)
      return nil unless timestamp

      Time.at(timestamp.to_i)
    end

    # The payload follows the webhook endpoint's API version, not the one in
    # config/initializers/stripe.rb. The billing period is on the subscription
    # before 2025-03-31.basil, and on each of its items from then on. Items billed
    # at different intervals have different periods: the subscription's is then
    # the latest start and the earliest end, so that it ends at the next renewal.
    # A date the payload does not give is left out, which keeps the stored one.
    # https://docs.stripe.com/changelog/basil/2025-03-31/deprecate-subscription-current-period-start-and-end
    # https://docs.stripe.com/billing/subscriptions/mixed-interval
    def billing_period(data)
      items = Array(data.dig("items", "data"))
      starts = data["current_period_start"] || items.filter_map { |item| item["current_period_start"] }.max
      ends = data["current_period_end"] || items.filter_map { |item| item["current_period_end"] }.min

      { current_period_start: safe_time(starts), current_period_end: safe_time(ends) }.compact
    end

    # Issue #24 — Schema column is `payload`, not `data`
    # Issue #23 — Log + report errors instead of silently swallowing them
    def log_billing_event(workspace, event_type, payload_data)
      workspace.billing_events.create!(
        event_type: event_type,
        payload: payload_data
      )
    rescue StandardError => e
      Rails.logger.error("[BillingService] Failed to log billing event: #{e.message}")
      Sentry.capture_exception(e) if defined?(Sentry)
    end
  end
end
