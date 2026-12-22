# frozen_string_literal: true

class AmplificationPost < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # The author's account may since have been deleted.
  belongs_to :submitted_by, class_name: "User", optional: true
  has_many :amplification_participants, dependent: :destroy
  has_many :amplification_actions, dependent: :delete_all
  has_many :participants, through: :amplification_participants, source: :user

  PLATFORMS = %w[linkedin twitter facebook instagram threads bluesky reddit].freeze

  # Validations
  validates :original_post_id, presence: true
  validates :platform, presence: true, inclusion: { in: PLATFORMS }
  validates :submitted_by_id, presence: true, on: :create

  # Scopes
  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :recent, -> { order(created_at: :desc) }
  scope :submitted_by_user, ->(user_id) { where(submitted_by_id: user_id) }
  scope :participated_by, lambda { |user_id|
    joins(:amplification_participants).where(amplification_participants: { user_id: user_id })
  }

  # Methods
  def participant_count
    amplification_participants.count
  end

  def user_participated?(user)
    amplification_participants.exists?(user_id: user.id)
  end

  # One entry per network post: { "platform", "id", "url", "name", "account_id" }.
  # "id" is what the network's API needs, nil when a pasted link does not name
  # it (Olli then offers only the link). A post shared from Slack lists every
  # network it went to; one submitted by link has a single entry.
  def targets
    linked = Array(live_links).filter_map do |link|
      link = link.to_h.stringify_keys
      next if link["platform"].blank?

      { "platform" => link["platform"], "id" => Amplification::Targets.post_id(link["platform"], link["id"], link["url"]),
        "url" => link["url"], "name" => link["name"], "account_id" => link["account_id"] }
    end
    primary = { "platform" => platform, "id" => Amplification::Targets.post_id(platform, original_post_id, post_url),
                "url" => post_url, "name" => nil, "account_id" => nil }
    linked = [primary] if linked.empty?
    linked.uniq { |target| [target["platform"], target["id"] || target["url"]] }
  end

  def target_for(platform)
    targets.find { |target| target["platform"] == platform }
  end
end
