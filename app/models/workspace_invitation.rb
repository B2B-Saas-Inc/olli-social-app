class WorkspaceInvitation < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # The author's account may since have been deleted.
  belongs_to :inviter, class_name: "User", foreign_key: :invited_by_id, inverse_of: false, optional: true
  validates :inviter, presence: true, on: :create

  # Enums
  enum :role, { admin: 0, member: 1, influencer: 2, vip: 3 }, prefix: true, validate: true

  # Validations
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :token, presence: true, uniqueness: true
  validates :role, presence: true
  validates :expires_at, presence: true

  # Callbacks
  before_validation :generate_token, on: :create
  before_validation :set_expiration, on: :create
  after_commit :release_seat, on: :destroy, if: -> { accepted_at.nil? && expires_at&.future? }

  # Scopes
  scope :pending, -> { where(accepted_at: nil).where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }
  scope :accepted, -> { where.not(accepted_at: nil) }

  # Methods
  def expired?
    expires_at < Time.current
  end

  def accepted?
    accepted_at.present?
  end

  def status
    return "accepted" if accepted?

    expired? ? "expired" : "pending"
  end

  def addressed_to?(address)
    email.casecmp?(address.to_s)
  end

  # Returns false if the invitation has expired or was already used. The row
  # lock re-reads it, so two simultaneous requests cannot both accept it.
  # Raises UsageEnforcementService::MemberLimitError if the seats have filled
  # since it was sent; the invitation then stays pending.
  def accept!(user)
    with_lock do
      next false if expired? || accepted?

      # Locked so two invitations cannot both take the last seat.
      Workspace.where(id: workspace_id).lock("FOR NO KEY UPDATE").pick(:id)
      UsageEnforcementService.new(workspace).check_member_limit!

      update!(accepted_at: Time.current)
      WorkspaceMembership.create!(
        user: user,
        workspace: workspace,
        role: role,
        status: :active,
        invited_by_id: invited_by_id,
        joined_at: Time.current
      )
      join_teams(user)
      true
    end
  end

  private

  # Teams deleted since the invitation was sent are skipped.
  def join_teams(user)
    workspace.teams.where(id: team_ids).find_each do |team|
      TeamMembership.find_or_create_by!(team: team, user: user)
    end
  end

  # A revoked invitation no longer holds the seat it was keeping.
  def release_seat
    ReleaseSeatsJob.perform_later(workspace_id)
  end

  def generate_token
    self.token ||= SecureRandom.urlsafe_base64(32)
  end

  def set_expiration
    self.expires_at ||= 7.days.from_now
  end
end
