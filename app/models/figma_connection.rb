# frozen_string_literal: true

# One person's Figma sign-in in a workspace. Studio uses it to read the frames
# that person can open and bring them in as templates. Tokens are encrypted as
# an Integration's are.
class FigmaConnection < ApplicationRecord
  include WorkspaceScoped

  belongs_to :user

  attr_encrypted :access_token, key: Integration::ENCRYPTION_KEY, algorithm: "aes-256-gcm"
  attr_encrypted :refresh_token, key: Integration::ENCRYPTION_KEY, algorithm: "aes-256-gcm"

  validates :user_id, uniqueness: { scope: :workspace_id }

  def token_expires_soon?
    token_expires_at.present? && token_expires_at < 5.minutes.from_now
  end
end
