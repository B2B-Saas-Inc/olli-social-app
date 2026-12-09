# frozen_string_literal: true

# Someone a workspace tags in posts, and who they are on each network. Post text
# names them with a token, "@[Name](mention:<id>)", which Mentions::Renderer turns
# into each network's own tag when the post is published.
class MentionProfile < ApplicationRecord
  include WorkspaceScoped

  KINDS = %w[person organization].freeze
  LINKEDIN_URN = /\Aurn:li:(person|organization):[A-Za-z0-9_-]+\z/
  # X, Threads and Instagram handles; Bluesky handles are domain names.
  HANDLE = /\A[A-Za-z0-9_.]{1,30}\z/
  BLUESKY_HANDLE = /\A[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+\z/
  BLUESKY_DID = /\Adid:(plc|web):[A-Za-z0-9._:%-]+\z/
  # The networks a person can be tagged on, and the field that holds them there.
  IDENTITIES = { "linkedin" => :linkedin_urn, "twitter" => :twitter_handle, "bluesky" => :bluesky_did,
                 "threads" => :threads_username, "instagram" => :instagram_username }.freeze

  belongs_to :created_by, class_name: "User", optional: true

  before_validation :normalize

  validates :name, presence: true, length: { maximum: 120 }
  validates :source_key, presence: true, uniqueness: { scope: :workspace_id }
  validates :kind, inclusion: { in: KINDS }
  validates :linkedin_urn, format: { with: LINKEDIN_URN }, allow_nil: true
  validates :twitter_handle, :threads_username, :instagram_username, format: { with: HANDLE }, allow_nil: true
  validates :bluesky_handle, format: { with: BLUESKY_HANDLE }, allow_nil: true
  validates :bluesky_did, format: { with: BLUESKY_DID }, allow_nil: true
  validate :bluesky_handle_and_did_together

  scope :recent, -> { where.not(last_used_at: nil).order(last_used_at: :desc) }

  def identity_on?(platform)
    field = IDENTITIES[platform]
    field.present? && self[field].present?
  end

  # The name LinkedIn must see in the tag: a person's own name (or part of it),
  # or a company's full name. LinkedIn shows any other name as plain text.
  def linkedin_display_name
    linkedin_name.presence || name
  end

  def identities
    { linkedin_urn: linkedin_urn, linkedin_name: linkedin_name, twitter_handle: twitter_handle,
      bluesky_handle: bluesky_handle, bluesky_did: bluesky_did, threads_username: threads_username,
      instagram_username: instagram_username }
  end

  private

  def normalize
    self.name = name.to_s.squish.presence
    self.linkedin_name = linkedin_name.to_s.squish.presence
    %i[twitter_handle threads_username instagram_username bluesky_handle].each do |field|
      self[field] = self[field].to_s.strip.delete_prefix("@").presence
    end
    self.bluesky_handle = bluesky_handle&.downcase
    self.linkedin_urn = linkedin_urn.to_s.strip.presence
    self.bluesky_did = bluesky_did.to_s.strip.presence
    self.avatar_url = nil unless avatar_url.to_s.start_with?("https://")
  end

  def bluesky_handle_and_did_together
    return if bluesky_handle.present? == bluesky_did.present?

    errors.add(:bluesky_did, "and handle are both needed to tag someone on Bluesky")
  end
end
