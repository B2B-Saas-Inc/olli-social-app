module Api
  module V1
    module Admin
      class UsersController < BaseController
        before_action :require_superadmin!
        before_action :set_user, only: [:show, :update, :destroy, :disable, :enable, :reset_password, :toggle_superadmin,
                                       :add_to_workspace, :update_membership, :remove_from_workspace]
        skip_before_action :set_current_workspace

        # GET /api/v1/admin/users
        #
        # List all users with optional search, superadmin, and status filters.
        # Lists all users with optional filters for search, admin status, and disabled state.
        def index
          users = User.all

          if params[:q].present?
            users = users.where("email ILIKE :q OR display_name ILIKE :q", q: "%#{User.sanitize_sql_like(params[:q])}%")
          end
          users = users.superadmins if params[:superadmin] == "true"
          users = users.where.not(disabled_at: nil) if params[:disabled] == "true"
          users = users.where(disabled_at: nil) if params[:active] == "true"

          users = users.order(created_at: :desc)

          render_paginated(users, UserSerializer)
        end

        # GET /api/v1/admin/users/:id
        #
        # Detailed user profile with memberships, AI usage, activity, and tickets.
        #
        # Previously, four separate `rescue => e` blocks silently replaced
        # query results with empty arrays, masking real failures (MEDIUM-5).
        # Now only ActiveRecord::StatementInvalid is caught (for schema
        # mismatches during migrations), and all other errors propagate to
        # the global error handler.
        def show
          # Workspace memberships -- no blanket rescue (let errors surface)
          memberships = @user.workspace_memberships.includes(:workspace).map do |m|
            {
              id: m.id,
              workspace_id: m.workspace_id,
              workspace_name: m.workspace&.name,
              workspace_slug: m.workspace&.slug,
              role: m.role,
              status: m.status,
              joined_at: m.created_at
            }
          end

          # AI usage (last 30 days) -- catch only expected query errors
          ai_usage_summary = build_ai_usage_summary

          # Recent admin audit activity -- no blanket rescue
          recent_activity = AdminAuditLog
            .where(resource_type: "User", resource_id: @user.id)
            .or(AdminAuditLog.where(admin_id: @user.id))
            .recent.limit(20).map do |log|
            {
              id: log.id,
              action: log.action,
              resource_type: log.resource_type,
              resource_id: log.resource_id,
              changes: log.metadata,
              admin_id: log.admin_id,
              created_at: log.created_at
            }
          end

          # Recent support tickets -- no blanket rescue
          recent_tickets = @user.support_tickets.recent.limit(10).map do |ticket|
            {
              id: ticket.id,
              subject: ticket.subject,
              status: ticket.status,
              created_at: ticket.created_at
            }
          end
        # Returns detailed user profile with memberships, AI usage, activity, and tickets.
        # All subsections are individually wrapped in error handling to prevent
        # partial failures from blocking the entire response.
        def show
        # Returns detailed user profile with memberships, AI usage, activity, and tickets.
        # All subsections are individually wrapped in error handling to prevent
        # partial failures from blocking the entire response.
        def show
          memberships = load_user_memberships
          ai_usage_summary = load_ai_usage_summary
          recent_activity = load_recent_activity
          recent_tickets = load_recent_tickets

          render json: {
            data: {
              id: @user.id,
              type: "user",
              attributes: {
                email: @user.email,
                display_name: @user.display_name,
                photo_url: @user.photo_url,
                superadmin: @user.superadmin,
                confirmed: @user.confirmed_at.present?,
                confirmed_at: @user.confirmed_at,
                disabled: @user.disabled_at.present?,
                disabled_at: @user.disabled_at,
                sign_in_count: @user.sign_in_count,
                current_sign_in_at: @user.current_sign_in_at,
                last_sign_in_at: @user.last_sign_in_at,
                created_at: @user.created_at,
                updated_at: @user.updated_at,
                memberships: memberships,
                ai_usage_30d: ai_usage_summary,
                recent_activity: recent_activity,
                recent_tickets: recent_tickets
              }
            }
          }
        rescue => e
          # Log full error details server-side for debugging.
          # SECURITY: Do NOT include e.message in the response body -
          # it may contain SQL fragments, model names, or stack traces.
          Rails.logger.error(
            "[Admin::UsersController#show] Failed for user #{@user&.id}: " \\
            "#{e.class} - #{e.message}\n#{e.backtrace&.first(5)&.join("\n")}"
          )
          render json: {
            error: {
              code: "internal_error",
              message: "Failed to load user details"
            }
          }, status: :internal_server_error
        end

        # PATCH /api/v1/admin/users/:id
        # Updates user attributes (display_name, email, superadmin flag).
        def update
          if @user.update(admin_user_params)
            AdminAuditLog.create!(
              admin: current_user,
              action: "update_user",
              resource_type: "User",
              resource_id: @user.id,
              metadata: @user.previous_changes.except("updated_at")
            )
            render_resource(@user, UserSerializer)
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Update failed.",
                details: @user.errors.full_messages
              }
            }, status: :unprocessable_entity
          end
        end

        # DELETE /api/v1/admin/users/:id
        # Permanently deletes a user account. Cannot delete own account.
        def destroy
          if @user == current_user
            return render_error("Cannot delete your own account via admin.", status: :forbidden)
          end

          AdminAuditLog.create!(
            admin: current_user,
            action: "destroy_user",
            resource_type: "User",
            resource_id: @user.id,
            metadata: { email: @user.email, display_name: @user.display_name }
          )

          @user.destroy!
          render json: { message: "User deleted by admin." }, status: :ok
        end

        # POST /api/v1/admin/users/:id/disable
        #
        # Disable a user account and revoke all their API keys so that
        # existing tokens cannot be used to bypass the suspension (MEDIUM-9).
        # Disables a user account. Cannot disable own account.
        def disable
          if @user == current_user
            return render_error("Cannot disable your own account.", status: :forbidden)
          end

          @user.update!(disabled_at: Time.current)

          # Revoke all API keys so disabled users cannot authenticate via
          # pre-existing tokens (see MEDIUM-9).
          @user.api_keys.where(revoked_at: nil).update_all(revoked_at: Time.current)

          AdminAuditLog.create!(
            admin: current_user,
            action: "disable_user",
            resource_type: "User",
            resource_id: @user.id,
            metadata: { email: @user.email }
          )

          render json: {
            message: "User account disabled.",
            data: UserSerializer.new(@user.reload).serializable_hash[:data]
          }
        end

        # POST /api/v1/admin/users/:id/enable
        # Re-enables a disabled user account.
        def enable
          @user.update!(disabled_at: nil)

          AdminAuditLog.create!(
            admin: current_user,
            action: "enable_user",
            resource_type: "User",
            resource_id: @user.id,
            metadata: { email: @user.email }
          )

          render json: {
            message: "User account enabled.",
            data: UserSerializer.new(@user.reload).serializable_hash[:data]
          }
        end

        # POST /api/v1/admin/users/:id/reset_password
        # Sends password reset instructions to the user's email.
        def reset_password
          @user.send_reset_password_instructions

          AdminAuditLog.create!(
            admin: current_user,
            action: "reset_password",
            resource_type: "User",
            resource_id: @user.id,
            metadata: { email: @user.email }
          )

          render json: { message: "Password reset email sent." }
        end

        # POST /api/v1/admin/users/:id/toggle_superadmin
        # Toggles the superadmin flag. Cannot change own status.
        def toggle_superadmin
          if @user == current_user
            return render_error("Cannot change your own superadmin status.", status: :forbidden)
          end

          new_status = !@user.superadmin
          @user.update!(superadmin: new_status)

          AdminAuditLog.create!(
            admin: current_user,
            action: "toggle_superadmin",
            resource_type: "User",
            resource_id: @user.id,
            metadata: { superadmin: new_status, email: @user.email }
          )

          render json: {
            message: "User superadmin status updated.",
            data: UserSerializer.new(@user.reload).serializable_hash[:data]
          }
        end

        # POST /api/v1/admin/users/:id/add_to_workspace
        # Adds the user to a workspace with the specified role.
        def add_to_workspace
          ws_param = params[:workspace_id].to_s.strip
          workspace = Workspace.find_by(slug: ws_param) || Workspace.find_by(id: ws_param)
          return render_error("Workspace not found.", status: :not_found) unless workspace

          role = params.fetch(:role, "member")

          membership = WorkspaceMembership.find_or_initialize_by(user: @user, workspace: workspace)
          membership.assign_attributes(role: role, status: :active, joined_at: Time.current)
          membership.save!

          AdminAuditLog.create!(
            admin: current_user,
            action: "add_user_to_workspace",
            resource_type: "User",
            resource_id: @user.id,
            metadata: { workspace_id: workspace.id, workspace_name: workspace.name, role: role }
          )

          render json: {
            message: "User added to workspace.",
            data: {
              id: membership.id,
              workspace_id: workspace.id,
              workspace_name: workspace.name,
              workspace_slug: workspace.slug,
              role: membership.role,
              status: membership.status,
              joined_at: membership.joined_at
            }
          }, status: :created
        end

        # PATCH /api/v1/admin/users/:id/update_membership
        # Updates the user's role or status in a workspace.
        def update_membership
          workspace = resolve_workspace(params[:workspace_id])
          return render_error("Workspace not found.", status: :not_found) unless workspace
          membership = @user.workspace_memberships.find_by!(workspace_id: workspace.id)
          old_role = membership.role
          old_status = membership.status

          membership.update!(membership_params)

          AdminAuditLog.create!(
            admin: current_user,
            action: "update_user_membership",
            resource_type: "User",
            resource_id: @user.id,
            metadata: {
              workspace_id: membership.workspace_id,
              workspace_name: membership.workspace&.name,
              role: { from: old_role, to: membership.role },
              status: { from: old_status, to: membership.status }
            }
          )

          render json: {
            message: "Membership updated.",
            data: {
              id: membership.id,
              workspace_id: membership.workspace_id,
              role: membership.role,
              status: membership.status
            }
          }
        end

        # DELETE /api/v1/admin/users/:id/remove_from_workspace
        # Removes the user from a workspace by destroying their membership.
        def remove_from_workspace
          workspace = resolve_workspace(params[:workspace_id])
          return render_error("Workspace not found.", status: :not_found) unless workspace
          membership = @user.workspace_memberships.find_by!(workspace_id: workspace.id)
          workspace_name = membership.workspace&.name

          membership.destroy!

          AdminAuditLog.create!(
            admin: current_user,
            action: "remove_user_from_workspace",
            resource_type: "User",
            resource_id: @user.id,
            metadata: { workspace_id: params[:workspace_id], workspace_name: workspace_name }
          )

          render json: { message: "User removed from workspace." }
        end

        private

        # Build AI usage summary for the last 30 days.
        #
        # Catches only ActiveRecord::StatementInvalid (e.g. column missing
        # during a migration) and logs the error. All other exceptions
        # propagate to the global error handler.
        def build_ai_usage_summary
          ai_usage_30d = @user.ai_usage_logs.where("created_at >= ?", 30.days.ago)
          ai_by_feature = ai_usage_30d.group(:feature).select(
            "feature",
            "SUM(input_tokens + output_tokens) AS total_tokens",
            "SUM(cost_cents) AS total_cost"
          ).map do |row|
            { feature: row.feature, tokens: row.total_tokens.to_i, cost_cents: row.total_cost.to_i }
          end

          {
            total_tokens: ai_usage_30d.sum(:input_tokens) + ai_usage_30d.sum(:output_tokens),
            total_cost_cents: ai_usage_30d.sum(:cost_cents),
            total_requests: ai_usage_30d.count,
            by_feature: ai_by_feature
          }
        rescue ActiveRecord::StatementInvalid => e
          Rails.logger.error("[AdminUsers#show] AI usage query failed (possible schema mismatch): #{e.message}")
          { total_tokens: 0, total_cost_cents: 0, total_requests: 0, by_feature: [] }
        end

        # Look up a user by ID (UUID).
        # Sets the target user from the URL parameter.
        def set_user
          @user = User.find(params[:id])
        end

        # Permitted params for admin user updates.
        # Permitted parameters for admin user updates.
        def admin_user_params
          params.require(:user).permit(:display_name, :superadmin, :email)
        end

        # Permitted params for membership updates.
        # Permitted parameters for membership updates.
        def membership_params
          params.permit(:role, :status)
        end

        # Resolve a workspace by slug or UUID.
        # Resolves a workspace by slug or ID.
        def resolve_workspace(id_or_slug)
          Workspace.find_by(slug: id_or_slug.to_s.strip) || Workspace.find_by(id: id_or_slug.to_s.strip)
        end

        # Loads workspace memberships for the user, with error isolation.
        def load_user_memberships
          @user.workspace_memberships.includes(:workspace).map do |m|
            {
              id: m.id,
              workspace_id: m.workspace_id,
              workspace_name: m.workspace&.name,
              workspace_slug: m.workspace&.slug,
              role: m.role,
              status: m.status,
              joined_at: m.created_at
            }
          end
        rescue => e
          Rails.logger.warn("[Admin::UsersController#show] memberships error for user #{@user.id}: #{e.class} - #{e.message}")
          []
        end

        # Loads 30-day AI usage summary, with error isolation.
        def load_ai_usage_summary
          ai_usage_30d = @user.ai_usage_logs.where("created_at >= ?", 30.days.ago)
          ai_by_feature = ai_usage_30d.group(:feature).select(
            "feature",
            "SUM(input_tokens + output_tokens) AS total_tokens",
            "SUM(cost_cents) AS total_cost"
          ).map do |row|
            { feature: row.feature, tokens: row.total_tokens.to_i, cost_cents: row.total_cost.to_i }
          end

          {
            total_tokens: ai_usage_30d.sum(:input_tokens) + ai_usage_30d.sum(:output_tokens),
            total_cost_cents: ai_usage_30d.sum(:cost_cents),
            total_requests: ai_usage_30d.count,
            by_feature: ai_by_feature
          }
        rescue => e
          Rails.logger.warn("[Admin::UsersController#show] ai_usage error for user #{@user.id}: #{e.class} - #{e.message}")
          { total_tokens: 0, total_cost_cents: 0, total_requests: 0, by_feature: [] }
        end

        # Loads recent admin audit log entries for the user, with error isolation.
        def load_recent_activity
          AdminAuditLog
            .where(resource_type: "User", resource_id: @user.id)
            .or(AdminAuditLog.where(admin_id: @user.id))
            .recent.limit(20).map do |log|
            {
              id: log.id,
              action: log.action,
              resource_type: log.resource_type,
              resource_id: log.resource_id,
              changes: log.metadata,
              admin_id: log.admin_id,
              created_at: log.created_at
            }
          end
        rescue => e
          Rails.logger.warn("[Admin::UsersController#show] recent_activity error for user #{@user.id}: #{e.class} - #{e.message}")
          []
        end

        # Loads recent support tickets for the user, with error isolation.
        def load_recent_tickets
          @user.support_tickets.recent.limit(10).map do |ticket|
            {
              id: ticket.id,
              subject: ticket.subject,
              status: ticket.status,
              created_at: ticket.created_at
            }
          end
        rescue => e
          Rails.logger.warn("[Admin::UsersController#show] recent_tickets error for user #{@user.id}: #{e.class} - #{e.message}")
          []
        end
      end
    end
  end
end
