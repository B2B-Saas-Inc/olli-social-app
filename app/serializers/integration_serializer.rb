# frozen_string_literal: true

class IntegrationSerializer
  include JSONAPI::Serializer

  attributes :platform, :integration_type, :status,
             :scopes, :connected_at, :last_sync_at,
             :created_at, :updated_at, :user_id

  attribute :token_expired do |integration|
    integration.token_expired?
  end

  attribute :token_expires_soon do |integration|
    integration.token_expires_soon?
  end

  attribute :platform_display_name do |integration|
    case integration.platform
    when "linkedin" then "LinkedIn"
    when "twitter" then "Twitter / X"
    when "slack" then "Slack"
    when "facebook" then "Facebook"
    when "instagram" then "Instagram"
    else integration.platform&.capitalize
    end
  end

  attribute :platform_user do |integration|
    settings = integration.platform_settings || {}

    case integration.platform
    when "linkedin"
      {
        display_name: settings["display_name"],
        email: settings["email"],
        profile_picture_url: settings["profile_picture_url"],
        selected_organization_id: settings["selected_organization_id"],
        selected_organization_name: settings["selected_organization_name"],
        selected_organization_logo_url: settings["selected_organization_logo_url"]
      }

    when "twitter", "instagram"
      {
        username: settings["username"]
      }
    when "facebook"
      {
        display_name: settings["display_name"]
      }
    when "slack"
      {
        team_id: settings["team_id"],
        team_name: settings["team_name"],
        bot_user_id: settings["bot_user_id"]
      }
    else
      {}
    end
  end

  attribute :capabilities do |integration|
    case integration.platform
    when "linkedin"
      %w[posts analytics organizations messaging mentions sync]
    when "twitter", "facebook", "instagram"
      %w[posts]
    when "slack"
      %w[channels messaging commands events]
    else
      []
    end
  end
end
