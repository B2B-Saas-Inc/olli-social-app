module Api
  module V1
    module Admin
      class WorkspacesController < BaseController
        before_action :set_workspace, only: %i[show update destroy suspend unsuspend impersonate update_subscription]

        # GET /api/v1/admin/workspaces
        def index
          workspaces = Workspace.includes(:owner, :workspace_subscription, :subscription_plan)

          workspaces = workspaces.search_by_name(params[:q]) if params[:q].present?
          workspaces = workspaces.suspended if params[:suspended] == "true"
          workspaces = workspaces.active if params[:active] == "true"

          workspaces = workspaces.order(created_at: :desc)

          pagy, records = paginate(workspaces)

          workspace_data = records.map do |ws|
            ai_usage = ws.ai_usage_logs.this_month
            {
              id: ws.id,
              type: "workspace",
              attributes: {
                name: ws.name,
                slug: ws.slug,
                logo_url: ws.logo_url,
                description: ws.description,
                domain: ws.domain,
                domain_verified: ws.domain_verified,
                health_score: ws.health_score,
                suspended: ws.suspended?,
                suspended_at: ws.suspended_at,
                active_member_count: ws.workspace_memberships.where(status: :active).count,
                current_plan_name: ws.subscription_plan&.name,
                ai_tokens_this_month: ai_usage.sum(:input_tokens) + ai_usage.sum(:output_tokens),
                ai_cost_cents_this_month: ai_usage.sum(:cost_cents),
                owner_email: ws.owner&.email,
                created_at: ws.created_at,
                updated_at: ws.updated_at
              }
            }
          end

          render json: { data: workspace_data, meta: pagination_meta(pagy) }
        end

        # GET /api/v1/admin/workspaces/:id
        def show
          members = @workspace.workspace_memberships
                              .includes(:user)
                              .where(status: :active)
                              .order(created_at: :asc)
                              .limit(20)

          member_list = members.map do |m|
            {
              id: m.user.id,
              email: m.user.email,
              display_name: m.user.display_name,
              photo_url: m.user.photo_url,
              role: m.role,
              joined_at: m.created_at
            }
          end

          subscription = @workspace.workspace_subscription
          plan = subscription&.subscription_plan

          integrations = @workspace.integrations.map do |i|
            {
              id: i.id,
              platform: i.platform,
              status: i.status,
              connected_at: i.created_at,
              connected_by: i.user&.display_name || i.user&.email
            }
          end

          ai_usage_this_month = @workspace.ai_usage_logs.this_month
          ai_tokens = ai_usage_this_month.sum(:input_tokens) + ai_usage_this_month.sum(:output_tokens)
          ai_cost = ai_usage_this_month.sum(:cost_cents)

          recent_invoices = @workspace.respond_to?(:invoices) ? @workspace.invoices.order(created_at: :desc).limit(5) : []
          invoice_data = recent_invoices.map do |inv|
            {
              id: inv.id,
              stripe_invoice_id: inv.try(:stripe_invoice_id),
              amount_cents: inv.try(:amount_cents) || 0,
              status: inv.try(:status),
              period_start: inv.try(:period_start),
              period_end: inv.try(:period_end),
              paid_at: inv.try(:paid_at),
              invoice_url: inv.try(:invoice_url),
              created_at: inv.created_at
            }
          end

          render json: {
            data: {
              id: @workspace.id,
              type: "workspace",
              attributes: {
                name: @workspace.name,
                slug: @workspace.slug,
                logo_url: @workspace.logo_url,
                description: @workspace.description,
                domain: @workspace.domain,
                domain_verified: @workspace.domain_verified,
                health_score: @workspace.health_score,
                settings: @workspace.settings,
                suspended: @workspace.suspended?,
                suspended_at: @workspace.suspended_at,
                suspended_by: @workspace.suspended_by,
                suspension_reason: @workspace.suspension_reason,
                created_at: @workspace.created_at,
                updated_at: @workspace.updated_at,
                active_member_count: @workspace.workspace_memberships.where(status: :active).count,
                owner: if @workspace.owner
                         {
                           id: @workspace.owner.id,
                           email: @workspace.owner.email,
                           display_name: @workspace.owner.display_name,
                           photo_url: @workspace.owner.photo_url
                         }
                       end,
                members: member_list,
                subscription: if subscription
                                {
                                  id: subscription.id,
                                  plan_name: plan&.name,
                                  plan_id: plan&.id,
                                  status: subscription.status,
                                  stripe_customer_id: subscription.try(:stripe_customer_id),
                                  stripe_subscription_id: subscription.try(:stripe_subscription_id),
                                  current_period_end: subscription.try(:current_period_end),
                                  manual_override: subscription.try(:manual_override) || false,
                                  billing_type: subscription.try(:billing_type),
                                  user_count: subscription.try(:user_count) || 0,
                                  price_per_user_cents: subscription.try(:price_per_user_cents) || 0
                                }
                              end,
                integrations: integrations,
                ai_usage: {
                  tokens_this_month: ai_tokens,
                  cost_cents_this_month: ai_cost,
                  requests_this_month: ai_usage_this_month.count
                },
                recent_invoices: invoice_data
              }
            }
          }
        end

        # PATCH /api/v1/admin/workspaces/:id
        def update
          if @workspace.update(admin_workspace_params)
            AdminAuditLog.create!(
              admin: current_user,
              action: "update_workspace",
              resource_type: "Workspace",
              resource_id: @workspace.id,
              metadata: @workspace.previous_changes.except("updated_at")
            )
            render_resource(@workspace, WorkspaceSerializer)
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Update failed.",
                details: @workspace.errors.full_messages
              }
            }, status: :unprocessable_content
          end
        end

        # DELETE /api/v1/admin/workspaces/:id
        def destroy
          AdminAuditLog.create!(
            admin: current_user,
            action: "destroy_workspace",
            resource_type: "Workspace",
            resource_id: @workspace.id,
            metadata: { name: @workspace.name, slug: @workspace.slug }
          )
          @workspace.destroy!
          render json: { message: "Workspace deleted by admin." }, status: :ok
        end

        # POST /api/v1/admin/workspaces/:id/suspend
        def suspend
          @workspace.update!(
            suspended_at: Time.current,
            suspended_by: current_user.id,
            suspension_reason: params[:reason]
          )

          AdminAuditLog.create!(
            admin: current_user,
            action: "suspend_workspace",
            resource_type: "Workspace",
            resource_id: @workspace.id,
            metadata: { reason: params[:reason] }
          )

          render json: {
            message: "Workspace suspended.",
            data: WorkspaceSerializer.new(@workspace).serializable_hash[:data]
          }
        end

        # POST /api/v1/admin/workspaces/:id/unsuspend
        def unsuspend
          @workspace.update!(
            suspended_at: nil,
            suspended_by: nil,
            suspension_reason: nil
          )

          AdminAuditLog.create!(
            admin: current_user,
            action: "unsuspend_workspace",
            resource_type: "Workspace",
            resource_id: @workspace.id,
            metadata: { workspace_name: @workspace.name }
          )

          render json: {
            message: "Workspace unsuspended.",
            data: WorkspaceSerializer.new(@workspace).serializable_hash[:data]
          }
        end

        # POST /api/v1/admin/workspaces/:id/impersonate
        def impersonate
          target_user = if params[:user_id].present?
                          user = User.find_by(id: params[:user_id])
                          return render_error("User not found.", status: :not_found) unless user

                          membership = @workspace.workspace_memberships.find_by(user: user, status: :active)
                          return render_error("User is not an active member of this workspace.", status: :unprocessable_entity) unless membership

                          user
                        else
                          @workspace.owner
                        end

          return render_error("Workspace has no owner.", status: :unprocessable_entity) unless target_user

          token, claims = impersonation_token_for(target_user)
          expires_at = Time.at(claims.fetch("exp")).utc.iso8601

          AdminAuditLog.create!(
            admin: current_user,
            action: "impersonate",
            resource_type: "Workspace",
            resource_id: @workspace.id,
            metadata: {
              workspace_name: @workspace.name,
              target_user_email: target_user.email,
              target_user_id: target_user.id,
              impersonated_as_owner: target_user.id == @workspace.owner&.id,
              token_jti: claims.fetch("jti"),
              token_expires_at: expires_at
            }
          )

          render json: {
            token: token,
            user: {
              id: target_user.id,
              email: target_user.email,
              display_name: target_user.display_name,
              photo_url: target_user.photo_url
            },
            workspace_id: @workspace.id,
            expires_at: expires_at,
            impersonation: true
          }
        end

        # PATCH /api/v1/admin/workspaces/:id/update_subscription
        #
        # Delegates all Stripe API interactions to BillingService so that no
        # direct Stripe calls are made from the controller layer (MEDIUM-3).
        def update_subscription
          plan = SubscriptionPlan.find(params[:plan_id])
          user_count = params[:user_count].presence&.to_i
          sync_to_stripe = params.fetch(:sync_to_stripe, true)
          sync_to_stripe = false if sync_to_stripe.to_s == "false"

          billing = StripeIntegration::BillingService.new(@workspace)
          subscription = billing.admin_update_subscription(
            plan: plan,
            user_count: user_count,
            sync_to_stripe: sync_to_stripe,
            manual_override: params.fetch(:manual_override, false)
          )

          AdminAuditLog.create!(
            admin: current_user,
            action: "update_subscription",
            resource_type: "Workspace",
            resource_id: @workspace.id,
            metadata: {
              plan_name: plan.name, plan_id: plan.id,
              user_count: subscription.user_count,
              sync_to_stripe: sync_to_stripe
            }
          )

          render json: {
            message: "Subscription updated to #{plan.name}.",
            data: {
              id: @workspace.id,
              type: "workspace",
              attributes: {
                name: @workspace.name,
                current_plan_name: plan.name,
                subscription_status: subscription.status,
                billing_type: subscription.billing_type,
                manual_override: subscription.manual_override?,
                user_count: subscription.user_count
              }
            }
          }
        rescue StripeIntegration::BillingService::BillingError => e
          render_error(e.message, status: :unprocessable_entity, code: "BILLING_ERROR")
        end

        private

        def set_workspace
          @workspace = Workspace.find(params[:id])
        end

        # A sign-in token for the user that expires in an hour and names the
        # admin, so ImpersonationGuard can tell it apart. Returns [token, claims].
        def impersonation_token_for(user)
          claims = Warden::JWTAuth::PayloadUserHelper.payload_for_user(user, :user).merge(
            "aud" => nil,
            "exp" => 1.hour.from_now.to_i,
            ImpersonationGuard::CLAIM => current_user.id
          )
          [Warden::JWTAuth::TokenEncoder.new.call(claims), claims]
        end

        def admin_workspace_params
          params.require(:workspace).permit(:name, :description, :health_score,
                                            :domain, :domain_verified, settings: {})
        end
      end
    end
  end
end
