# frozen_string_literal: true

# Canonical definition of the WorkspaceInvitation model.
#
# This model lives here and ONLY here. Do not redefine this class in any
# other file. A previous paste error (audit finding MEDIUM-8) caused the
# entire class to be duplicated within this file. Ruby's class-reopening
# semantics meant it did not crash, but the second definition silently
# overrode the first.
#
# If you need to extend this model with concerns, use `include` rather
# than reopening the class in a separate file.
class WorkspaceInvitation < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # -- Associations --
  belongs_to :inviter, class_name: "User", foreign_key: :invited_by_id, inverse_of: false

  # -- Enums --
  enum :role, { admin: 0, member: 1, influencer: 2, vip: 3 }, prefix: true

  # -- Validations --
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :token, presence: true, uniqueness: true
  validates :role, presence: true
  validates :expires_at, presence: true

  # -- Callbacks --
  before_validation :generate_token, on: :create
  before_validation :set_expiration, on: :create

  # -- Scopes --
  scope :pending, -> { where(accepted_at: nil).where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }
  scope :accepted, -> { where.not(accepted_at: nil) }

  # Check whether the invitation has passed its expiration date.
  #
  # @return [Boolean]
  def expired?
    expires_at < Time.current
  end

  # Check whether the invitation has been accepted.
  #
  # @return [Boolean]
  def accepted?
    accepted_at.present?
  end

  # Accept the invitation and create a workspace membership for the user.
  #
  # Returns false without side-effects if the invitation is expired or
  # already accepted. Wraps the update and membership creation in a
  # transaction for atomicity.
  #
  # @param user [User] the user accepting the invitation
  # @return [Boolean] true on success, false if expired/already accepted
  def accept!(user)
    return false if expired? || accepted?

    transaction do
      update!(accepted_at: Time.current)
      WorkspaceMembership.create!(
        user: user,
        workspace: workspace,
        role: role,
        status: :active,
        invited_by_id: invited_by_id,
        joined_at: Time.current
      )
    end
    true
  end

  private

  # Generate a cryptographically random URL-safe token for the invitation.
  def generate_token
    self.token ||= SecureRandom.urlsafe_base64(32)
  end

  # Default the expiration to 7 days from now if not explicitly set.
  def set_expiration
    self.expires_at ||= 7.days.from_now
  end
end
