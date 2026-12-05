# frozen_string_literal: true

module Social
  # Which OAuth apps this deployment has credentials for.
  module Providers
    REQUIRED_ENV = {
      "linkedin" => %w[LINKEDIN_CLIENT_ID LINKEDIN_CLIENT_SECRET LINKEDIN_REDIRECT_URI],
      "twitter" => %w[TWITTER_CLIENT_ID TWITTER_CLIENT_SECRET TWITTER_REDIRECT_URI],
      "facebook" => %w[FACEBOOK_APP_ID FACEBOOK_APP_SECRET FACEBOOK_REDIRECT_URI],
      "instagram" => %w[FACEBOOK_APP_ID FACEBOOK_APP_SECRET INSTAGRAM_LOGIN_CONFIG_ID INSTAGRAM_REDIRECT_URI]
    }.freeze

    def self.configured?(platform)
      REQUIRED_ENV.fetch(platform).all? { |key| ENV[key].present? }
    end

    def self.status
      REQUIRED_ENV.keys.index_with { |platform| configured?(platform) }
    end
  end
end
