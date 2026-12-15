# frozen_string_literal: true

# Every transactional email with sample data. In development, open
# /rails/mailers/transactional_email. The mailer specs render these too, so a
# preview that stops working fails CI.
class TransactionalEmailPreview < ActionMailer::Preview
  def confirmation_instructions
    AuthMailer.confirmation_instructions(user, "preview-token")
  end

  def reset_password_instructions
    AuthMailer.reset_password_instructions(user, "preview-token")
  end

  def workspace_invitation
    invitation = WorkspaceInvitation.new(
      workspace: workspace, inviter: FactoryBot.build_stubbed(:user, display_name: "Priya Shah"),
      email: user.email, token: "preview-token", expires_at: 7.days.from_now
    )
    WorkspaceMailer.invitation(invitation)
  end

  def payment_failed
    BillingMailer.payment_failed(workspace)
  end

  def trial_ending
    BillingMailer.trial_ending(workspace, 3.days.from_now)
  end

  def subscription_canceled
    BillingMailer.subscription_canceled(workspace)
  end

  def reconnect
    integration = FactoryBot.build_stubbed(:integration, workspace: workspace, user: user, platform: "linkedin")
    ConnectionMailer.reconnect(user, integration)
  end

  def general_notification
    notification = Notification.new(
      title: "Your scheduled post went live",
      body: "Your LinkedIn post \"Three things we learned from our Q4 launch\" was published.",
      data: { "link" => "/app/acme-co/calendar" }
    )
    NotificationMailer.general_notification(user, notification)
  end

  def amplification_request
    AmplificationMailer.amplification_request(user, amplification_post, workspace)
  end

  def amplification_submission_confirmation
    AmplificationMailer.submission_confirmation(user, amplification_post, workspace)
  end

  def contact_sales_inquiry
    AdminMailer.contact_sales_inquiry(
      name: "Jordan Lee", company: "Northwind Co", email: "jordan@northwind.example", user_count: 40,
      message: "We run social for six regional teams and want one place to plan and approve posts.\nCan we get a demo this week?"
    )
  end

  private

  def user
    @user ||= FactoryBot.build_stubbed(:user, display_name: "Test Account", email: "test.account@example.com")
  end

  def workspace
    @workspace ||= FactoryBot.build_stubbed(:workspace, name: "Acme Co", slug: "acme-co", owner: user)
  end

  def amplification_post
    AmplificationPost.new(
      platform: "linkedin", post_url: "https://www.linkedin.com/posts/example",
      content_preview: "Three things we learned from our Q4 launch, and what we would do differently.",
      target_audience: "Marketing leaders at B2B SaaS companies"
    )
  end
end
