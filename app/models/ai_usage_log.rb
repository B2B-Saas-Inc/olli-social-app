class AiUsageLog < ApplicationRecord
  include WorkspaceScoped

  # model_name column conflicts with ActiveRecord's reserved method - allow it
  def self.instance_method_already_implemented?(method_name)
    return false if method_name == "model_name"

    super
  end

  belongs_to :user

  # Validations
  validates :model_name, presence: true
  validates :feature, presence: true
  validates :input_tokens, numericality: { greater_than_or_equal_to: 0 }
  validates :output_tokens, numericality: { greater_than_or_equal_to: 0 }
  validates :cost_cents, numericality: { greater_than_or_equal_to: 0 }

  # Scopes
  scope :by_model, ->(model) { where(model_name: model) }
  scope :by_feature, ->(feature) { where(feature: feature) }
  scope :recent, -> { order(created_at: :desc) }
  scope :this_month, -> { where("ai_usage_logs.created_at >= ?", Time.current.beginning_of_month) }

  # Methods
  def total_tokens
    input_tokens + output_tokens
  end

  def cost_dollars
    cost_cents / 100.0
  end
end
