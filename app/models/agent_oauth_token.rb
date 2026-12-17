# frozen_string_literal: true

# What an agent app holds after a person consents: a short-lived access token
# and a refresh token that is replaced on every use. A request made with one
# acts as the person, with their own role in each workspace, under the rules
# for API keys.
class AgentOAuthToken < ApplicationRecord
  ACCESS_PREFIX = "olli_at_"
  REFRESH_PREFIX = "olli_rt_"
  ACCESS_LIFETIME = 1.hour
  REFRESH_LIFETIME = 60.days
  # last_used_at is for the person's list of connected apps, so it need not be
  # written on every request.
  TOUCH_EVERY = 5.minutes

  belongs_to :agent_oauth_client
  belongs_to :user

  scope :live, -> { where(revoked_at: nil).where("refresh_expires_at > ?", Time.current) }

  # Tokens are 256 random bits, so a plain digest is safe to look up by.
  def self.digest(raw)
    Digest::SHA256.hexdigest(raw.to_s)
  end

  def self.authenticate(raw)
    return nil unless raw.to_s.start_with?(ACCESS_PREFIX)

    token = includes(:user).find_by(access_token_digest: digest(raw), revoked_at: nil)
    token if token && token.expires_at > Time.current
  end

  def touch_last_used
    return if last_used_at && last_used_at > TOUCH_EVERY.ago

    update_column(:last_used_at, Time.current)
  end
end
