class DomainVerification < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # Validations
  validates :domain, presence: true
  validates :verification_token, presence: true, uniqueness: true
  validates :workspace_id, uniqueness: true

  # Callbacks
  before_validation :generate_verification_token, on: :create

  # Scopes
  scope :verified, -> { where.not(verified_at: nil) }
  scope :unverified, -> { where(verified_at: nil) }

  # Methods
  def verified?
    verified_at.present?
  end

  def verify!
    update!(verified_at: Time.current)
    workspace.update!(domain_verified: true, domain_verified_at: Time.current)
  end

  private

  def generate_verification_token
    self.verification_token ||= "olli-verify-#{SecureRandom.hex(16)}"
  end
end
