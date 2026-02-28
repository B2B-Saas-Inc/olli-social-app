# frozen_string_literal: true

class NotificationService
  def initialize(workspace:)
    @workspace = workspace
  end

  # Create and deliver a notification through all configured channels
  def notify(user:, title:, notification_type:, body: nil, link: nil, metadata: {})
    notification = @workspace.notifications.create!(
      user: user,
      title: title,
      body: body,
      notification_type: notification_type,
      data: metadata.merge(link: link).compact
    )

    # Use the orchestrator to deliver through all channels
    NotificationOrchestratorService.new(
      workspace: @workspace,
      user: user,
      notification: notification
    ).deliver!

    notification
  end

  # Notify multiple users (e.g., all team members)
  def notify_users(users:, title:, notification_type:, body: nil, link: nil, metadata: {})
    users.each do |user|
      notify(
        user: user,
        title: title,
        notification_type: notification_type,
        body: body,
        link: link,
        metadata: metadata
      )
    end
  end

  # Notify all workspace admins
  def notify_admins(title:, notification_type:, body: nil, link: nil, metadata: {})
    admin_users = @workspace.admin_members
    notify_users(
      users: admin_users,
      title: title,
      notification_type: notification_type,
      body: body,
      link: link,
      metadata: metadata
    )
  end

  # Convenience method: campaign assignment notification
  def campaign_assigned(campaign:, user:, assigned_by:)
    notify(
      user: user,
      title: "You have been assigned to campaign: #{campaign.title}",
      notification_type: "campaign_assigned",
      body: "#{assigned_by.display_name || assigned_by.email} assigned you to the campaign '#{campaign.title}'.",
      link: "/campaigns/#{campaign.id}",
      metadata: { campaign_id: campaign.id, assigned_by_id: assigned_by.id }
    )
  end

  # Convenience method: amplification request notification
  def amplification_request(amplification_post:, user:, submitted_by:)
    notify(
      user: user,
      title: "New amplification request",
      notification_type: "amplification_request",
      body: "#{submitted_by.display_name || submitted_by.email} submitted a post for amplification. Please engage!",
      link: "/amplification/#{amplification_post.id}",
      metadata: { amplification_post_id: amplification_post.id, submitted_by_id: submitted_by.id }
    )
  end
end

