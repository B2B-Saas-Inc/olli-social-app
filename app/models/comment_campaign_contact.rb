# frozen_string_literal: true

# One person in a comment campaign: what they have done and what was sent.
# The words of their comment and messages are never stored.
class CommentCampaignContact < ApplicationRecord
  STATUSES = %w[pending sending awaiting_reply awaiting_follow delivered opted_out failed].freeze
  WAITING = %w[awaiting_reply awaiting_follow].freeze
  UNCERTAIN = "Meta did not confirm this message. It may have been sent, so Olli did not send it again."

  belongs_to :comment_campaign
  belongs_to :social_account, optional: true

  validates :status, inclusion: { in: STATUSES }

  scope :waiting, -> { where(status: WAITING) }
  scope :newest_first, -> { order(commented_at: :desc, id: :desc) }

  # Takes the contact for one send. False when another worker already has it.
  def claim!(from, **changes)
    taken = self.class.where(id: id, status: from).update_all(status: "sending", updated_at: Time.current, **changes) == 1
    reload if taken
    taken
  end
end
