class WorkspaceSubscription < ApplicationRecord
  include Auditable

  belongs_to :workspace
  belongs_to :subscription_plan

  # Enums
  enum :status, { active: 0, past_due: 1, canceled: 2, trialing: 3, incomplete: 4 }, prefix: true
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

  # The status enum uses `prefix: true`, so Rails generates `status_active?`
  # and `status_trialing?` instead of `active?` and `trialing?`.
  # Billable#enforce_active_subscription calls `subscription.active?` and
  # `subscription.trialing?`, so we provide plain-name wrappers here.
  def active?
    status_active?
  end

  def trialing?
    status_trialing? && trial_ends_at.present? && trial_ends_at > Time.current
  end

  def monthly_revenue_cents
    user_count * price_per_user_cents
  end
end
