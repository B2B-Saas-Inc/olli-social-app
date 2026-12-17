# frozen_string_literal: true

# Automations (spec 7, 12.2). Members read; admins change. New automations are
# created off and turned on with enable, which checks every step first.
module Api
  module V1
    class AutomationsController < BaseController
      require_module :automations

      before_action :set_automation, except: %i[index create]

      PERMITTED = [:name, :trigger_type, :rss_feed_id, :studio_template_id, :campaign_id, :prompt_mode, :schedule_mode,
                   :hold_for_approval, :writer, { social_account_ids: [], field_map: Automation::FIELDS }].freeze

      # GET /v1/workspaces/:workspace_id/automations
      def index
        authorize Automation.new(workspace: current_workspace)
        automations = policy_scope(current_workspace.automations)
                      .includes(:rss_feed, :studio_template, :campaign).ordered.to_a
        render json: AutomationSerializer.new(automations).serializable_hash.merge(meta: overview(automations))
      end

      # GET /v1/workspaces/:workspace_id/automations/:id
      def show
        authorize @automation
        render_resource(@automation, AutomationSerializer)
      end

      # POST /v1/workspaces/:workspace_id/automations
      # A webhook automation's signing secret is returned here once, as meta.webhook_secret.
      def create
        automation = current_workspace.automations.build(automation_params.merge(created_by: current_user, enabled: false))
        authorize automation
        return invalid(automation) unless automation.save

        meta = automation.webhook? ? { webhook_secret: automation.webhook_secret } : nil
        render_resource(automation, AutomationSerializer, status: :created, meta: meta)
      end

      # PATCH /v1/workspaces/:workspace_id/automations/:id
      # Saving as an admin makes them the person the automation writes and posts as.
      def update
        authorize @automation
        @automation.assign_attributes(automation_params.merge(created_by: @automation.created_by || current_user))
        secret = issue_secret_if_switched_to_webhook
        return invalid(@automation) unless @automation.save
        return disable_unready if @automation.enabled && @automation.readiness_problems.any?

        render_resource(@automation, AutomationSerializer, meta: secret && { webhook_secret: secret })
      end

      # DELETE /v1/workspaces/:workspace_id/automations/:id
      def destroy
        authorize @automation
        @automation.destroy!
        head :no_content
      end

      # POST /v1/workspaces/:workspace_id/automations/:id/enable
      def enable
        authorize @automation
        ::Automations::Toggle.new(@automation, user: current_user).enable!
        render_resource(@automation, AutomationSerializer)
      rescue ::Automations::Toggle::NotReady => e
        render_error(e.message, code: "automation_not_ready", details: e.problems)
      end

      # POST /v1/workspaces/:workspace_id/automations/:id/disable
      def disable
        authorize @automation
        ::Automations::Toggle.new(@automation, user: current_user).disable!
        render_resource(@automation, AutomationSerializer)
      end

      # POST /v1/workspaces/:workspace_id/automations/:id/test
      # Runs on the newest item (or a sample webhook body), saves a draft and
      # schedules nothing. The run finishes in the background.
      def test
        authorize @automation
        problems = @automation.readiness_problems - ["Create a signing secret."]
        return render_error(problems.first, code: "automation_not_ready", details: problems) if problems.any?

        run = ::Automations::Trigger.new(@automation).test!
        render_resource(run, AutomationRunSerializer, status: :accepted)
      end

      # POST /v1/workspaces/:workspace_id/automations/:id/rotate_secret
      def rotate_secret
        authorize @automation
        return render_error("Only a webhook automation has a signing secret.", code: "not_webhook") unless @automation.webhook?

        secret = @automation.rotate_secret!
        render_resource(@automation, AutomationSerializer, meta: { webhook_secret: secret })
      end

      private

      def set_automation
        @automation = current_workspace.automations.find(params[:id])
      end

      def automation_params
        source = params[:automation].presence || params
        source.permit(*PERMITTED)
      end

      # A webhook automation that had no token yet gets one, and its secret once.
      def issue_secret_if_switched_to_webhook
        return unless @automation.webhook? && @automation.webhook_token.blank?

        @automation.webhook_token = SecureRandom.urlsafe_base64(32)
        @automation.webhook_secret = "whsec_#{SecureRandom.hex(32)}"
      end

      # An edit that leaves an enabled automation unable to run turns it off.
      def disable_unready
        problems = @automation.readiness_problems
        @automation.update!(enabled: false)
        render_resource(@automation, AutomationSerializer,
                        meta: { warnings: [{ code: "automation_turned_off", message: "Turned off: #{problems.first}" }] })
      end

      def invalid(automation)
        render_error(automation.errors.full_messages.first, code: "invalid_automation", details: automation.errors.full_messages)
      end

      # The state sentence's numbers (spec 7.2): how many are on, runs this month.
      def overview(automations)
        runs = current_workspace.automation_runs.real.this_month(current_workspace.tz)
        { total: automations.size, enabled: automations.count(&:enabled), runs_this_month: runs.count }
      end
    end
  end
end
