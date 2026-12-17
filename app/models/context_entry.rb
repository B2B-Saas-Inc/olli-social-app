# frozen_string_literal: true

# One thing Olli's agents know about a workspace or one of its authors (see
# ContextStore). Entries are never edited in place: a change is a new entry
# that supersedes the old one, which is retired.
class ContextEntry < ApplicationRecord
  # voice: how the brand, or one author, writes. rule: what to always or never
  # do. fact, product, audience: what posts may draw on. insight: what the
  # analytics agent found; it expires.
  KINDS = %w[voice rule fact product audience insight].freeze
  STATUSES = %w[proposed active rejected retired].freeze
  SOURCE_TYPES = %w[setting user agent].freeze

  belongs_to :workspace
  belongs_to :author, class_name: "User", optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :approved_by, class_name: "User", optional: true
  belongs_to :agent_run, optional: true
  belongs_to :supersedes, class_name: "ContextEntry", optional: true
  has_many :events, class_name: "ContextEntryEvent", dependent: :delete_all

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :source_type, inclusion: { in: SOURCE_TYPES }
  validates :body, presence: true, length: { maximum: 10_000 }
  validates :title, length: { maximum: 200 }
  validates :fingerprint, presence: true

  before_validation :set_fingerprint

  scope :live, -> { where(status: "active").where("context_entries.expires_at IS NULL OR context_entries.expires_at > ?", Time.current) }
  scope :proposed, -> { where(status: "proposed") }
  scope :current, -> { where(status: %w[active proposed]) }
  # Entries about the whole workspace, and those about +author+.
  scope :for_author, ->(author) { where(author_id: [nil, author&.id].uniq) }

  def self.fingerprint_for(kind:, body:, author_id: nil)
    Digest::SHA256.hexdigest([kind, author_id, body.to_s.downcase.squish].join("|"))
  end

  def from_setting?
    source_type == "setting"
  end

  def expired?
    expires_at.present? && expires_at <= Time.current
  end

  private

  def set_fingerprint
    self.fingerprint = self.class.fingerprint_for(kind: kind, body: body, author_id: author_id)
  end
end
