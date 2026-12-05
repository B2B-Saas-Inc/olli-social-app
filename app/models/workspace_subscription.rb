class WorkspaceSubscription < ApplicationRecord
  include Auditable

  belongs_to :workspace
  belongs_to :subscription_plan

  # Enums
  enum :status, { active: 0, past_due: 1, canceled: 2, trialing: 3, incomplete: 4, unpaid: 5 }, prefix: true
  enum :billing_type, { stripe: "stripe", manual: "manual", invoice: "invoice" }, default: "stripe"

  # Validations
  validates :workspace_id, uniqueness: true
  validates :status, presence: true
  validates :user_count, numericality: { greater_than_or_equal_to: 0 }
  validates :price_per_user_cents, numericality: { greater_than_or_equal_to: 0 }

  # Scopes
  scope :active_or_trialing, -> { where(status: %i[active trialing]) }
  scope :past_due, -> { where(status: :past_due) }
  scope :expiring_soon, -> { where("current_period_end < ?", 7.days.from_now) }

  # Methods

  # Whether the status lets the workspace use the product. A past-due payment
  # keeps access while Stripe retries it; when retries run out Stripe moves the
  # subscription to canceled or unpaid, or leaves it past due, as the account's
  # failed-payment settings say.
  def grants_access?
    active? || trialing? || status_past_due?
  end

  # Whether the workspace's requests go through. A subscription a SysAdmin
  # assigned by hand bypasses Stripe, whatever its status.
  def permits_use?
    manual_override? || grants_access?
  end

  # The status enum uses `prefix: true`, so Rails generates `status_active?`
  # and `status_trialing?` instead of `active?` and `trialing?`. These are the
  # plain-name wrappers, and `trialing?` also checks the end date.
  def active?
    status_active?
  end

  def trialing?
    status_trialing? && trial_ends_at.present? && trial_ends_at > Time.current
  end

  # How many active members the workspace may have, given the seats its plan
  # includes. Nil is unlimited. A count a SysAdmin set by hand replaces the
  # plan's. On a plan Stripe bills per seat, user_count is the quantity billed,
  # which adds seats beyond the included ones.
  def seat_cap(included)
    return user_count if manual_override? && user_count.positive?
    return included if included.nil? || !billed_by_stripe?

    [included, user_count].max
  end

  def monthly_revenue_cents
    user_count * price_per_user_cents
  end

  private

  def billed_by_stripe?
    stripe_subscription_id.present? && !subscription_plan.free?
  end
end
