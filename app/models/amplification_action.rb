# frozen_string_literal: true

# A member's like, comment or repost of an amplified post, sent through their
# own connected account, or a share they report themselves on a network whose
# API cannot act for a person. A verified action carries the network's id for
# what it created.
class AmplificationAction < ApplicationRecord
  include WorkspaceScoped

  KINDS = %w[like comment repost share].freeze
  STATUSES = %w[pending sending verified failed unconfirmed self_reported].freeze
  SOURCES = %w[web slack].freeze
  # Statuses that are settled or still on their way: asking again changes nothing.
  STANDING = %w[pending sending verified unconfirmed self_reported].freeze
  COMMENT_MAX = 1_250

  belongs_to :amplification_post
  belongs_to :user
  # Null once the account is disconnected and deleted; the proof stays.
  belongs_to :social_account, optional: true

  validates :platform, inclusion: { in: SocialAccount::PLATFORMS }
  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :source, inclusion: { in: SOURCES }
  validates :body, presence: true, length: { maximum: COMMENT_MAX }, if: -> { kind == "comment" }
  validates :kind, uniqueness: { scope: %i[amplification_post_id user_id platform] }

  scope :verified, -> { where(status: "verified") }
  scope :credited, -> { where(status: %w[verified self_reported]) }

  def verified?
    status == "verified"
  end

  def self_reported?
    status == "self_reported"
  end
end
