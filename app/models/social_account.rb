# frozen_string_literal: true

# One place a post can be published: a personal profile or a company page.
class SocialAccount < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  PLATFORMS = %w[linkedin twitter facebook instagram threads bluesky youtube].freeze
  ACCOUNT_TYPES = %w[personal organization].freeze
  # Platforms where the API cannot tell a person from a brand, so the owner says.
  OWNER_TYPED_PLATFORMS = %w[twitter instagram threads bluesky youtube].freeze

  belongs_to :user
  belongs_to :integration
  has_many :calendar_events, dependent: :nullify

  # Facebook Pages publish with their own page token. Other accounts use the
  # integration's token and leave this empty.
  attr_encrypted :access_token, key: Integration::ENCRYPTION_KEY, algorithm: "aes-256-gcm"

  enum :status, { active: 0, inactive: 1 }, prefix: true

  validates :platform, presence: true, inclusion: { in: PLATFORMS }
  validates :account_type, presence: true, inclusion: { in: ACCOUNT_TYPES }
  validates :external_id, presence: true, uniqueness: { scope: :integration_id }
  validates :name, presence: true
  validates :min_gap_minutes, numericality: { only_integer: true, in: 0..1440 }, allow_nil: true

  # Accounts a member may see and publish to: their own, plus every company
  # account in the workspace when they administer it.
  def self.available_to(user, workspace)
    membership = user.workspace_memberships.find_by(workspace: workspace, status: :active)
    return none unless membership

    scope = status_active.where(workspace: workspace)
    own = scope.where(user: user)
    membership.role_admin? ? own.or(scope.where(account_type: "organization")) : own
  end

  # Where a member may address a new post: what is available to them, less the
  # company pages the workspace does not publish as.
  def self.destinations_for(user, workspace)
    available = available_to(user, workspace)

    Social::CompanyPages.new(workspace).chosen.reduce(available.where(account_type: "personal")) do |scope, (platform, id)|
      scope.or(available.where(account_type: "organization", platform: platform, external_id: id))
    end
  end

  def usable_by?(someone)
    membership = someone.workspace_memberships.find_by(workspace_id: workspace_id, status: :active)
    return false unless membership
    return true if user_id == someone.id

    account_type == "organization" && membership.role_admin?
  end

  def connected?
    status_active? && integration.status_active? &&
      user.workspace_memberships.exists?(workspace_id: workspace_id, status: :active)
  end

  after_update :drop_changed_company_mailbox, if: :mailbox_identity_changed?

  def mailbox_identity_changed?
    saved_change_to_external_id? || saved_change_to_account_type? || saved_change_to_status? ||
      saved_change_to_workspace_id? || saved_change_to_user_id? || saved_change_to_integration_id?
  end

  def drop_changed_company_mailbox
    CompanyMailbox.where(social_account_id: id).delete_all
  end

  # The picture to show for this account. Meta's and LinkedIn's addresses stop
  # working after a while and some networks give none, so the company's logo or
  # the owner's photo stands in.
  def picture_url
    return avatar_url if avatar_url.present? && !picture_expired?

    account_type == "organization" ? PublicBlobUrl.for(workspace.logo_attachment) : user.photo_url.presence
  end

  def publishing_token
    access_token.presence || integration.access_token
  end

  private

  # Meta signs its picture addresses with a hex time (oe), LinkedIn with a
  # decimal one (e).
  def picture_expired?
    uri = URI.parse(avatar_url)
    query = URI.decode_www_form(uri.query.to_s).to_h
    ends = case uri.host.to_s
           when /(\A|\.)(fbcdn\.net|cdninstagram\.com)\z/ then query["oe"].to_s.hex
           when /(\A|\.)licdn\.com\z/ then query["e"].to_i
           end
    ends.to_i.positive? && ends < Time.current.to_i
  rescue URI::Error, ArgumentError
    true
  end
end
