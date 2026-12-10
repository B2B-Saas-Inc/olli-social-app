# frozen_string_literal: true

# Devise calls these with (record, token, opts). opts carries mail header
# overrides: on reconfirmation it sets :to to the unconfirmed address.
class AuthMailer < ApplicationMailer
  def confirmation_instructions(user, token, opts = {})
    @user = user
    @token = token
    @confirmation_url = "#{frontend_url}/auth/confirm?token=#{token}"

    mail({ to: @user.email, subject: "Confirm your Olli Social account" }.merge(opts))
  end

  def reset_password_instructions(user, token, opts = {})
    @user = user
    @token = token
    @reset_url = "#{frontend_url}/auth/reset-password?token=#{token}"

    mail({ to: @user.email, subject: "Reset your Olli Social password" }.merge(opts))
  end
end
