# frozen_string_literal: true

class AmplificationMailer < ApplicationMailer
  def amplification_request(user, post, workspace)
    @user = user
    @post = post
    @workspace = workspace
    @frontend_url = ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")
    @dashboard_link = "#{@frontend_url}/app/#{@workspace.slug}/amplification"
    @post_url = post.post_url
    # Reddit bans asking for votes, so its email never does.
    @ways_to_help = if post.platform == "reddit"
                      "The best way to help: read it, and add a comment if you have something to say. " \
                        "Reddit bans coordinated voting, so please don't vote as a favor."
                    else
                      "The quickest ways to help: like it, leave a real comment, or share it with your network."
                    end

    mail(
      to: @user.email,
      subject: "Your team needs your help amplifying a post on #{Social::PostRules::NAMES.fetch(@post.platform, @post.platform.to_s.capitalize)}"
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
      subject: "Your post is out for amplification"
    )
  end
end
