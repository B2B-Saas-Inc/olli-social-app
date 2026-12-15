require "bcrypt"

class ApiKey < ApplicationRecord
  belongs_to :user

  TOKEN_PREFIX = "olli_sk_"
  MAX_KEYS_PER_USER = 10

  validates :name, presence: true, length: { maximum: 100 }
  validates :token_prefix, presence: true
  validates :token_digest, presence: true
  validate :user_key_limit, on: :create

  def self.generate_for(user, name:, newsletter_workspace_id: nil)
    raw_token = "#{TOKEN_PREFIX}#{SecureRandom.hex(32)}"
    api_key = user.api_keys.create!(
      name: name, newsletter_workspace_id: newsletter_workspace_id,
      token_prefix: raw_token[0, 16],
      token_digest: BCrypt::Password.create(raw_token)
    )
    { api_key: api_key, token: raw_token }
  end

  def self.authenticate(raw_token)
    return nil unless raw_token&.start_with?(TOKEN_PREFIX)

    prefix = raw_token[0, 16]
    candidates = where(token_prefix: prefix).includes(:user)
    candidates.find { |k| BCrypt::Password.new(k.token_digest) == raw_token }
  end

  private

  def user_key_limit
    return unless user

    return unless user.api_keys.count >= MAX_KEYS_PER_USER

    errors.add(:base, "Maximum of #{MAX_KEYS_PER_USER} API keys allowed per user")
  end
end
