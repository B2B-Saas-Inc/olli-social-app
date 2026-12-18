# frozen_string_literal: true

module MemberImport
  # Invites people picked from a directory, buying the seats they need first.
  #
  # #preview says what the import costs: seats over those the plan includes,
  # the price of one, and Stripe's own figures for the new total and what is
  # charged today. #import! takes the seat count and proration date the preview
  # gave back, so that what is charged is what the admin saw. Seats are bought
  # before anyone is invited, and a charge that fails invites no one.
  class Importer
    class Error < StandardError
      def code = "import_failed"
    end

    class NothingToImport < Error
      def code = "nothing_to_import"
    end

    class NoSeats < Error
      def code = "no_seats"
    end

    # The seats needed or the price changed since the preview, or it is stale.
    class QuoteChanged < Error
      def code = "quote_changed"
    end

    class PaymentFailed < Error
      def code = "payment_failed"
    end

    ROLES = %w[member admin].freeze

    # Stripe takes a proration date only inside the current period; a preview
    # older than this is shown again rather than charged.
    QUOTE_TTL = 30.minutes

    def initialize(workspace, inviter)
      @workspace = workspace
      @inviter = inviter
    end

    def preview(emails)
      selection = Selection.new(@workspace, emails)
      seats = Seats.new(@workspace, adding: selection.invitable.size)
      # First, as it can find that Stripe already bills the seats.
      billing = billing_preview(seats)

      { people: selection.as_json, seats: seats_json(seats), billing: billing }
    end

    # Returns the invitations created.
    def import!(emails:, role: "member", quantity: nil, proration_date: nil)
      raise Error, "Choose member or admin." unless ROLES.include?(role)

      selection = Selection.new(@workspace, emails)
      raise NothingToImport, "Everyone picked is already a member or invited." if selection.invitable.empty?

      invitations = @workspace.with_lock("FOR NO KEY UPDATE") do
        # Read again under the lock: someone may have joined or been invited.
        selection = Selection.new(@workspace, emails)
        seats = Seats.new(@workspace, adding: selection.invitable.size)
        buy_seats(seats, quantity, proration_date) unless seats.enough?
        selection.invitable.map { |email| invite(email, role) }
      end

      invitations.each { |invitation| WorkspaceMailer.invitation(invitation).deliver_later }
      invitations
    end

    private

    def billing_preview(seats)
      return if seats.enough? || !seats.purchasable?

      proration_date = Time.current.to_i
      quote = billing.preview_seats(quantity: seats.needed, proration_date: proration_date)
      quote&.merge(quantity: seats.needed, included: seats.included,
                   extra_seats: seats.needed - seats.included,
                   added_seats: seats.needed - quote[:current_quantity],
                   proration_date: proration_date)
    end

    def buy_seats(seats, quantity, proration_date)
      raise NoSeats, seats.refusal_message unless seats.purchasable?
      raise QuoteChanged, "The number of seats needed has changed. Review the new total." unless quantity.to_i == seats.needed
      raise QuoteChanged, "That price has expired. Review it again." unless fresh?(proration_date)

      billing.buy_seats!(quantity: seats.needed, proration_date: proration_date.to_i)
    rescue StripeIntegration::BillingService::SeatPaymentFailed => e
      raise PaymentFailed, e.message
    rescue StripeIntegration::BillingService::BillingError => e
      Rails.error.report(e, handled: true, context: { workspace_id: @workspace.id, feature: "member_import" })
      raise PaymentFailed, "Stripe could not add the seats, so no one was invited. Try again in a moment."
    end

    def fresh?(proration_date)
      at = Integer(proration_date.to_s, exception: false)
      at.present? && at <= Time.current.to_i && at > QUOTE_TTL.ago.to_i
    end

    # Through the same seat check as a single invitation.
    def invite(email, role)
      UsageEnforcementService.new(@workspace)
                             .check_member_limit!(held: @workspace.workspace_invitations.pending.count)
      @workspace.workspace_invitations.create!(email: email, role: role, inviter: @inviter)
    rescue UsageEnforcementService::MemberLimitError => e
      raise NoSeats, e.message
    end

    def seats_json(seats)
      { held: seats.held, adding: seats.adding, needed: seats.needed, cap: seats.cap,
        included: seats.included, enough: seats.enough?,
        refusal: (seats.refusal_message unless seats.enough? || seats.purchasable?) }
    end

    def billing
      @billing ||= StripeIntegration::BillingService.new(@workspace)
    end
  end
end
