# frozen_string_literal: true

# Mail about a social network connection that needs someone to act.
class ConnectionMailer < ApplicationMailer
  def reconnect(user, integration)
    notice = Social::ReconnectNotice.for(integration)
    @user = user
    @title = notice.title
    @message = notice.message(user)
    @settings_url = "#{frontend_url}#{notice.settings_path}"

    # The subject is in config/locales.
    mail(to: @user.email, subject: default_i18n_subject(network: notice.network))
  end
end
