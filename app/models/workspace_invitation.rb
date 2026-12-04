class WorkspaceInvitation < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  belongs_to :inviter, class_name: "User", foreign_key: :invited_by_id, inverse_of: false

  # Enums
  enum :role, { admin: 0, member: 1, influencer: 2, vip: 3 }, prefix: true

  # Validations
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :token, presence: true, uniqueness: true
  validates :role, presence: true
  validates :expires_at, presence: true

  # Callbacks
  before_validation :generate_token, on: :create
  before_validation :set_expiration, on: :create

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

  def generate_token
    self.token ||= SecureRandom.urlsafe_base64(32)
  end

  def set_expiration
    self.expires_at ||= 7.days.from_now
  end
end
