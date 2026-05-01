# frozen_string_literal: true

class UserPointBalance < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  validates :total_earned, numericality: { greater_than_or_equal_to: 0 }
  validates :total_redeemed, numericality: { greater_than_or_equal_to: 0 }

  def available_points
    total_earned - total_redeemed
  end

  def can_afford?(points)
    available_points >= points
  end

  def add_points!(amount)
    increment!(:total_earned, amount)
  end

  def deduct_points!(amount)
    raise "Insufficient points" unless can_afford?(amount)

    increment!(:total_redeemed, amount)
  end
end
