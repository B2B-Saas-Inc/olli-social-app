# frozen_string_literal: true

module MemberImport
  # How many seats a workspace needs to invite +adding+ more people, and
  # whether it can buy the missing ones. Members and pending invitations both
  # hold a seat, as in WorkspaceInvitationsController. Only a plan Stripe bills
  # per seat, on a subscription that is paid up or in its trial, can buy seats
  # here; every other workspace is held to the seats it has.
  class Seats
    # Why a workspace cannot have more seats here. Shown to the admin.
    REFUSALS = {
      free: "The Free plan has one seat. Upgrade to the Team plan in Billing to add people.",
      manual: "This workspace's seats are set by Olli. Contact us to add seats.",
      past_due: "The last payment for this workspace failed. Update the payment method in Billing before adding seats.",
      not_billed: "Seats can't be added to this subscription here. Manage seats in Billing."
    }.freeze

    attr_reader :adding

    def initialize(workspace, adding:)
      @workspace = workspace
      @adding = adding
      @plan_service = PlanFeatureService.new(workspace)
    end

    # Seats held now: active members and pending invitations.
    def held
      @held ||= @plan_service.active_members_count + @workspace.workspace_invitations.pending.count
    end

    def needed = held + adding

    # Seats the workspace may fill now; nil is unlimited.
    def cap = @plan_service.features[:max_members]

    # Seats the plan includes before any is billed, such as the Team plan's 3.
    def included = @plan_service.features_for(plan)[:max_members]

    def enough? = cap.nil? || needed <= cap

    def purchasable? = refusal.nil?

    # Nil when seats can be bought; otherwise the REFUSALS key.
    def refusal
      return :free if plan.nil? || plan.free?
      return :manual if subscription.manual_override?
      return :past_due if subscription.status_past_due? || subscription.status_unpaid?
      return :not_billed unless billed_per_seat?

      nil
    end

    def refusal_message = REFUSALS.fetch(refusal)

    def plan = subscription&.subscription_plan

    private

    def subscription = @workspace.workspace_subscription

    def billed_per_seat?
      subscription.stripe_subscription_id.present? && !included.nil? &&
        (subscription.active? || subscription.trialing?)
    end
  end
end
