class NotificationService
class << self
def notify(user: nil, user_id: nil, workspace:, type:, title:, body: nil, data: {})
target_user = user || User.find(user_id)

  notification = Notification.create!(  
    user: target_user,  
    workspace: workspace,  
    notification_type: type,  
    title: title,  
    body: body,  
    data: data  
  )

  # Broadcast via ActionCable if available  
  broadcast_to_user(target_user, workspace, notification)

  notification  
end

def notify_workspace_members(workspace:, type:, title:, body: nil, data: {}, exclude_user: nil)  
  workspace.workspace_memberships.active_members.find_each do |membership|  
    next if exclude_user && membership.user_id == exclude_user.id

    notify(  
      user: membership.user,  
      workspace: workspace,  
      type: type,  
      title: title,  
      body: body,  
      data: data  
    )  
  end  
end

private

def broadcast_to_user(user, workspace, notification)  
  ActionCable.server.broadcast(  
    "notifications_#{user.id}_#{workspace.id}",  
    {  
      type: "new_notification",  
      notification: {  
        id: notification.id,  
        notification_type: notification.notification_type,  
        title: notification.title,  
        body: notification.body,  
        data: notification.data,  
        created_at: notification.created_at  
      }  
    }  
  )  
rescue => e  
  Rails.logger.warn("Failed to broadcast notification: #{e.message}")  
end  
end
end

