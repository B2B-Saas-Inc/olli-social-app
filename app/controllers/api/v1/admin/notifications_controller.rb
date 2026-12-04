module Api
  module V1
    module Admin
      class NotificationsController < BaseController
        # Announcements per broadcast job, so a send to everyone is not one
        # enqueue per user, nor one job that holds a worker for all of them.
        BROADCAST_BATCH_SIZE = 500

        # GET /api/v1/admin/notifications
        def index
          notifications = Notification
                          .where(notification_type: "system_announcement")
                          .includes(:user, :workspace)
                          .order(created_at: :desc)
                          .limit(50)

          notification_data = notifications.map do |n|
            {
              id: n.id,
              title: n.title,
              body: n.try(:body),
              notification_type: n.notification_type,
              workspace_id: n.workspace_id,
              workspace_name: n.workspace&.name,
              user_email: n.user&.email,
              read: n.read?,
              created_at: n.created_at
            }
          end

          this_month = Notification.where("created_at >= ?", Time.current.beginning_of_month)
          delivery_stats = {
            total_sent: this_month.count,
            in_app_sent: this_month.count,
            read_count: this_month.where.not(read_at: nil).count,
            read_rate: this_month.count > 0 ? (this_month.where.not(read_at: nil).count.to_f / this_month.count * 100).round(1) : 0,
            announcements_sent: this_month.where(notification_type: "system_announcement").count
          }

          render json: {
            data: notification_data,
            delivery_stats: delivery_stats
          }
        end

        # POST /api/v1/admin/notifications
        def create
          title = params[:title]
          message = params[:message]
          target = params[:target]
          channels = params[:channels] || ["in_app"]

          return render_error("Title and message are required.", status: :unprocessable_entity) unless title.present? && message.present?

          # Disabled and unconfirmed accounts get none, however it is targeted.
          eligible_users = User.confirmed.where(disabled_at: nil)
          # The memberships an announcement may be filed under.
          filing_memberships = WorkspaceMembership.active_members
          target_users = if target == "all"
                           eligible_users
                         elsif target.is_a?(Array)
                           filing_memberships = filing_memberships.where(workspace_id: target)
                           eligible_users.joins(:workspace_memberships).merge(filing_memberships).distinct
                         else
                           return render_error("Target must be 'all' or an array of workspace IDs.", status: :unprocessable_entity)
                         end

          created_count = 0
          unbroadcast_ids = []
          target_users.find_each do |user|
            # One announcement each, even to someone in several targeted
            # workspaces: it goes to the one they have been a member of longest.
            workspace_id = user.workspace_memberships.merge(filing_memberships).first&.workspace_id
            next unless workspace_id

            notification = Notification.create!(
              user: user,
              workspace_id: workspace_id,
              notification_type: "system_announcement",
              title: title,
              body: message,
              data: {
                admin_id: current_user.id,
                channels: channels,
                sent_at: Time.current.iso8601
              }
            )
            created_count += 1

            unbroadcast_ids << notification.id
            broadcast_later(unbroadcast_ids.slice!(0..)) if unbroadcast_ids.size >= BROADCAST_BATCH_SIZE
          end
          broadcast_later(unbroadcast_ids) if unbroadcast_ids.any?

          AdminAuditLog.create!(
            admin: current_user,
            action: "send_announcement",
            resource_type: "Notification",
            resource_id: "broadcast",
            metadata: {
              title: title,
              target: target,
              channels: channels,
              recipients_count: created_count
            }
          )

          render json: {
            message: "Announcement sent to #{created_count} users.",
            recipients_count: created_count
          }, status: :created
        end

        # GET /api/v1/admin/notifications/stats
        def stats
          this_month = Notification.where("created_at >= ?", Time.current.beginning_of_month)
          last_month = Notification.where(created_at: 1.month.ago.all_month)

          total_this_month = this_month.count
          read_this_month = this_month.where.not(read_at: nil).count
          total_last_month = last_month.count
          read_last_month = last_month.where.not(read_at: nil).count

          render json: {
            data: {
              this_month: {
                total_sent: total_this_month,
                in_app_sent: total_this_month,
                read_count: read_this_month,
                read_rate: total_this_month > 0 ? (read_this_month.to_f / total_this_month * 100).round(1) : 0
              },
              last_month: {
                total_sent: total_last_month,
                in_app_sent: total_last_month,
                read_count: read_last_month,
                read_rate: total_last_month > 0 ? (read_last_month.to_f / total_last_month * 100).round(1) : 0
              },
              by_type: Notification.where("created_at >= ?", Time.current.beginning_of_month)
                                   .group(:notification_type)
                                   .count
                                   .map { |type, count| { type: type, count: count } }
            }
          }
        end

        private

        # The announcements are saved by now, and open apps also poll for them.
        # Failing the request here would invite a resend, and so duplicates.
        def broadcast_later(notification_ids)
          AnnouncementBroadcastJob.perform_later(notification_ids)
        rescue StandardError => e
          Rails.logger.error("[Admin::Notifications] Announcement broadcast scheduling failed: #{e.message}")
        end
      end
    end
  end
end
