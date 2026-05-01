# frozen_string_literal: true

class IncentiveReward < ApplicationRecord
  include WorkspaceScoped

  belongs_to :workspace
  has_many :point_redemptions, dependent: :destroy

  REWARD_TYPES = %w[gift_card cash swag time_off experience].freeze

  validates :name, presence: true
  validates :reward_type, presence: true, inclusion: { in: REWARD_TYPES }
  validates :point_cost, presence: true, numericality: { greater_than: 0 }
  validates :quantity_available, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true

  scope :active_rewards, -> { where(active: true) }
  scope :available, -> { active_rewards.where("quantity_available IS NULL OR quantity_available > quantity_redeemed") }

  def available?
    active? && (quantity_available.nil? || quantity_available > quantity_redeemed)
  end

  def remaining
    return Float::INFINITY if quantity_available.nil?

    quantity_available - quantity_redeemed
  end
end
