# frozen_string_literal: true

# The one-time code a person's consent produces. The agent app exchanges it,
# with its PKCE verifier, for tokens.
class AgentOAuthCode < ApplicationRecord
  LIFETIME = 5.minutes

  belongs_to :agent_oauth_client
  belongs_to :user

  def expired?
    expires_at <= Time.current
  end
end
