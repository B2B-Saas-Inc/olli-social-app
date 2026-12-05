class SubscriptionPlan < ApplicationRecord
  include Auditable

  has_many :workspace_subscriptions, dependent: :restrict_with_error
  has_many :usage_quotas, dependent: :destroy

  # A blank form field means the plan is not sold by the year.
  normalizes :annual_stripe_price_id, with: ->(value) { value.presence }

  # Validations
  validates :annual_price_cents, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validate :yearly_price_is_complete
  validates :name, presence: true
  validates :slug, presence: true, uniqueness: { case_sensitive: false }
  validates :price_per_user_cents, numericality: { greater_than_or_equal_to: 0 }

  # Scopes
  scope :active, -> { where(active: true, archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }
  scope :free, -> { where(price_per_user_cents: 0) }
  scope :paid, -> { where("price_per_user_cents > 0") }
  # The plans that carry a Stripe price, as their monthly or their yearly one.
  scope :sold_at, ->(price_id) { where(stripe_price_id: price_id).or(where(annual_stripe_price_id: price_id)) }

  # Methods
  def free?
    price_per_user_cents.zero?
  end

  def archived?
    archived_at.present?
  end

  # The Stripe prices the plan is sold at, monthly first.
  def price_ids = [stripe_price_id, annual_stripe_price_id].compact_blank

  # The price for billing at that interval. A plan without a yearly price has
  # only the monthly one to give.
  def price_id_for(interval) = (annual_stripe_price_id if interval == "year") || stripe_price_id

  # "month" or "year" for one of the plan's prices, nil for any other.
  def interval_for(price_id)
    return if price_id.blank?
    return "year" if price_id == annual_stripe_price_id

    "month" if price_id == stripe_price_id
  end

  def price_per_user_dollars
    price_per_user_cents / 100.0
  end

  def limit_for(feature)
    limits.fetch(feature.to_s, 0)
  end

  def has_feature?(feature)
    features.include?(feature.to_s)
  end

  private

  def yearly_price_is_complete
    if annual_stripe_price_id.present? != annual_price_cents.present?
      errors.add(:base, "A yearly price needs both its Stripe price ID and its amount")
    end
    return unless annual_stripe_price_id.present? && annual_stripe_price_id == stripe_price_id

    errors.add(:annual_stripe_price_id, "must differ from the monthly price")
  end
end
