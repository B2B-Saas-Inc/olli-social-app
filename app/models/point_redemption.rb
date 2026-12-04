# frozen_string_literal: true

class PointRedemption < ApplicationRecord
  include WorkspaceScoped

  # The author's account may since have been deleted.
  belongs_to :user, optional: true
  validates :user, presence: true, on: :create
  belongs_to :workspace
  belongs_to :incentive_reward
  belongs_to :approved_by, class_name: "User", optional: true

  enum :status, { pending: "pending", approved: "approved", fulfilled: "fulfilled", rejected: "rejected" }

  validates :points_spent, presence: true, numericality: { greater_than: 0 }

  scope :recent, -> { order(created_at: :desc) }

  def approve!(admin_user, notes: nil)
    transaction do
      update!(status: :approved, approved_by: admin_user, approved_at: Time.current, admin_notes: notes)
      incentive_reward.increment!(:quantity_redeemed)
      user_balance = UserPointBalance.find_by!(user: user, workspace: workspace)
      user_balance.deduct_points!(points_spent)
    end
  end

  def fulfill!(notes: nil)
    update!(status: :fulfilled, fulfilled_at: Time.current, admin_notes: [admin_notes, notes].compact.join("\n"))
  end

  def reject!(admin_user, notes: nil)
    update!(status: :rejected, approved_by: admin_user, approved_at: Time.current, admin_notes: notes)
  end
end
