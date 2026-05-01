# frozen_string_literal: true

class LifecycleMailer < ApplicationMailer
  def welcome(user)
    @user = user
    @getting_started_url = "#{frontend_url}/onboarding"

    mail(
      to: @user.email,
      subject: "Welcome to olli!"
    )
  end

  def onboarding_tips(user, tip_number)
    @user = user
    @tip_number = tip_number
    @dashboard_url = frontend_url

    subjects = {
      1 => "Get started: Connect your LinkedIn account",
      2 => "Tip: Create your first campaign",
      3 => "Tip: Invite your team to olli"
    }

    mail(
      to: @user.email,
      subject: subjects.fetch(tip_number, "Tips for getting the most out of olli")
    )
  end
end
