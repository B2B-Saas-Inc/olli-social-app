# frozen_string_literal: true

# An AI agent app (Claude, ChatGPT, another MCP client) that registered itself
# to ask people for access. Clients are public: they hold no secret and prove
# themselves with PKCE, so anyone may register one, and a registration alone
# grants nothing.
class AgentOAuthClient < ApplicationRecord
  MAX_REDIRECT_URIS = 10
  LOOPBACK_HOSTS = %w[localhost 127.0.0.1 [::1]].freeze

  has_many :agent_oauth_codes, dependent: :delete_all
  has_many :agent_oauth_tokens, dependent: :delete_all

  validates :name, presence: true, length: { maximum: 100 }
  validates :client_uri, :logo_uri, length: { maximum: 2000 }
  validate :redirect_uris_allowed

  # The consent screen shows where the person will be sent, so a name copied
  # from a well-known app cannot pass a stranger's address off as that app's.
  def redirect_host(uri)
    URI.parse(uri).host
  end

  # Exact match, except that a native app's loopback address may use any port
  # (RFC 8252, section 7.3).
  def redirect_uri_registered?(uri)
    return false if uri.blank?
    return true if redirect_uris.include?(uri)

    requested = self.class.parse_redirect(uri)
    return false unless requested && LOOPBACK_HOSTS.include?(requested.host)

    redirect_uris.any? do |registered|
      known = self.class.parse_redirect(registered)
      known && known.scheme == requested.scheme && known.host == requested.host && known.path == requested.path
    end
  end

  def self.parse_redirect(uri)
    parsed = URI.parse(uri.to_s)
    return nil unless parsed.is_a?(URI::HTTP) && parsed.host.present? && parsed.fragment.nil? && parsed.userinfo.nil?
    return nil unless parsed.scheme == "https" || LOOPBACK_HOSTS.include?(parsed.host)

    parsed
  rescue URI::InvalidURIError
    nil
  end

  private

  def redirect_uris_allowed
    uris = Array(redirect_uris)
    return errors.add(:redirect_uris, "must have at least one address") if uris.empty?
    return errors.add(:redirect_uris, "has more than #{MAX_REDIRECT_URIS} addresses") if uris.size > MAX_REDIRECT_URIS

    uris.each do |uri|
      next if uri.is_a?(String) && uri.length <= 2000 && self.class.parse_redirect(uri)

      errors.add(:redirect_uris, "must be https addresses, or http on localhost, without a fragment")
      break
    end
  end
end
