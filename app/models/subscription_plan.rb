class SubscriptionPlan < ApplicationRecord
  include Auditable

  has_many :workspace_subscriptions, dependent: :restrict_with_error
  has_many :usage_quotas, dependent: :destroy

  # Validations
  validates :name, presence: true
  validates :slug, presence: true, uniqueness: { case_sensitive: false }
  validates :price_per_user_cents, numericality: { greater_than_or_equal_to: 0 }

  # Scopes
  scope :active, -> { where(active: true, archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }
  scope :free, -> { where(price_per_user_cents: 0) }
  scope :paid, -> { where("price_per_user_cents > 0") }

  # Methods
  def free?
    price_per_user_cents.zero?
  end

  def archived?
    archived_at.present?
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
end
