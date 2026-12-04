# frozen_string_literal: true

class TrackedProfile < ApplicationRecord
  include WorkspaceScoped

  belongs_to :workspace
  # The author's account may since have been deleted.
  belongs_to :added_by, class_name: "User", optional: true
  validates :added_by, presence: true, on: :create
  belongs_to :campaign, optional: true
  belongs_to :user, optional: true # linked if they\'ve connected OAuth

  PROFILE_TYPES = %w[vip influencer].freeze
  COMPENSATION_MODELS = %w[none per_post per_impression flat].freeze
  INVITE_STATUSES = %w[pending invited connected declined].freeze

  validates :profile_type, presence: true, inclusion: { in: PROFILE_TYPES }
  validates :display_name, presence: true
  validates :compensation_model, inclusion: { in: COMPENSATION_MODELS }

  scope :active_profiles, -> { where(active: true) }
  scope :vips, -> { where(profile_type: "vip") }
  scope :influencers, -> { where(profile_type: "influencer") }
  scope :connected, -> { where(invite_status: "connected") }

  before_create :generate_invite_token

  def compute_compensation
    return 0.0 if compensation_model == "none"
    return 0.0 unless cached_metrics.present?

    case compensation_model
    when "per_post"
      post_count = cached_metrics["post_count"].to_i
      post_count * compensation_rate.to_f
    when "per_impression"
      impressions = cached_metrics["total_impressions"].to_i
      impressions * compensation_rate.to_f
    when "flat"
      compensation_rate.to_f
    else
      0.0
    end
  end

  private

  def generate_invite_token
    self.invite_token ||= SecureRandom.urlsafe_base64(24)
  end
end
