# frozen_string_literal: true

class AuthMailer < ApplicationMailer
  def confirmation_instructions(user, token)
    @user = user
    @token = token
    @confirmation_url = "#{frontend_url}/auth/confirm?token=#{token}"

    mail(
      to: @user.email,
      subject: "Confirm your olli account"
    )
  end

  def reset_password_instructions(user, token)
    @user = user
    @token = token
    @reset_url = "#{frontend_url}/auth/reset-password?token=#{token}"

    mail(
      to: @user.email,
      subject: "Reset your olli password"
    )
  end
end
