class FeatureUsage < ApplicationRecord
  include WorkspaceScoped

  belongs_to :user, optional: true

  # Validations
  validates :feature, presence: true
  validates :period, presence: true
  validates :count, numericality: { greater_than_or_equal_to: 0 }
  validates :feature, uniqueness: { scope: %i[workspace_id user_id period] }

  # Scopes
  scope :for_period, ->(period) { where(period: period) }
  scope :for_feature, ->(feature) { where(feature: feature) }
  scope :current_month, -> { where(period: Time.current.strftime("%Y-%m")) }

  # Methods
  def self.current_period
    Time.current.strftime("%Y-%m")
  end

  def self.increment_usage!(workspace_id:, feature:, user_id: nil, amount: 1)
    record = find_or_initialize_by(
      workspace_id: workspace_id,
      user_id: user_id,
      feature: feature,
      period: current_period
    )
    record.count += amount
    record.save!
    record
  end
end
