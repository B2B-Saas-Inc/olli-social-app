# frozen_string_literal: true

# Mail about a social network connection that needs someone to act.
class ConnectionMailer < ApplicationMailer
  def linkedin_reconnect(user, integration)
    @user = user
    @message = Linkedin::ReconnectNotice.message(integration, user)
    @settings_url = "#{frontend_url}#{Linkedin::ReconnectNotice.settings_path(integration.workspace)}"

    # The subject is in config/locales.
    mail(to: @user.email)
  end
end
