# frozen_string_literal: true

class AmplificationMailer < ApplicationMailer
  default from: ENV.fetch("RESEND_FROM_EMAIL", "noreply@ollisocial.com")

  def amplification_request(user, post, workspace)
    @user = user
    @post = post
    @workspace = workspace
    @frontend_url = ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")
    @dashboard_link = "#{@frontend_url}/app/#{@workspace.slug}/amplification"
    @post_url = post.post_url

    mail(
      to: @user.email,
      subject: "Your team needs your help amplifying a post on #{@post.platform.capitalize}"
    )
  end

  def submission_confirmation(user, post, workspace)
    @user = user
    @post = post
    @workspace = workspace
    @frontend_url = ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")
    @dashboard_link = "#{@frontend_url}/app/#{@workspace.slug}/amplification"

    mail(
      to: @user.email,
      subject: "Your post has been submitted for amplification"
    )
  end
end
