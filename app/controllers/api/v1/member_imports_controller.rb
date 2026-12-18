# frozen_string_literal: true

# Controller: MemberImportsController
# Workspace admins invite people listed in the workspace's Slack team or their
# Google Workspace directory. Each person gets the usual invitation email, and
# seats the plan bills for are bought, after a priced preview, before anyone
# is invited.
module Api
  module V1
    class MemberImportsController < BaseController
      before_action :require_workspace_admin!
      before_action :authorize_import
      before_action :limit_selection, only: %i[preview create]

      skip_after_action :verify_policy_scoped

      # GET /v1/workspaces/:workspace_id/member_import/slack
      def slack
        integration = current_workspace.integrations.where(platform: "slack", status: :active).order(:connected_at).first
        unless integration
          return render_error("Connect Slack in Settings, Integrations, to import its members.",
                              code: "slack_not_connected", status: :unprocessable_content)
        end

        render_directory(MemberImport::SlackDirectory.new(integration).call)
      rescue MemberImport::Directory::Error => e
        render_error(e.message, code: "directory_unavailable", status: :bad_gateway)
      end

      # GET /v1/workspaces/:workspace_id/member_import/google/:import_id
      def google
        result = MemberImport::Store.read(params[:import_id], user: current_user, workspace: current_workspace)
        unless result
          return render_error("That directory list has expired. Import from Google again.",
                              code: "import_expired", status: :not_found)
        end

        render_directory(result)
      end

      # POST /v1/workspaces/:workspace_id/member_import/preview
      def preview
        render json: { data: importer.preview(emails) }
      rescue StripeIntegration::BillingService::BillingError => e
        Rails.error.report(e, handled: true, context: { workspace_id: current_workspace.id, feature: "member_import" })
        render_error("Stripe couldn't price the new seats. Try again in a moment.", code: "billing_error",
                                                                                    status: :bad_gateway)
      end

      # POST /v1/workspaces/:workspace_id/member_import
      def create
        invitations = importer.import!(emails: emails, role: params.fetch(:role, "member").to_s,
                                       quantity: params[:quantity], proration_date: params[:proration_date])

        PosthogService.capture(distinct_id: current_user.id, event: "members_imported",
                               properties: { workspace_id: current_workspace.id, source: params[:source].to_s,
                                             count: invitations.size })
        render json: { data: { invited: invitations.map(&:email) } }, status: :created
      rescue MemberImport::Importer::Error => e
        render_error(e.message, code: e.code, status: error_status(e))
      end

      private

      def authorize_import
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
      end

      def importer
        MemberImport::Importer.new(current_workspace, current_user)
      end

      def emails
        Array(params[:emails]).map(&:to_s)
      end

      def limit_selection
        return if emails.size <= MemberImport::Selection::MAX

        render_error("Pick at most #{MemberImport::Selection::MAX} people at a time.", code: "too_many",
                                                                                       status: :unprocessable_content)
      end

      def render_directory(result)
        render json: { data: result.for_workspace(current_workspace).as_json }
      end

      def error_status(error)
        case error
        when MemberImport::Importer::PaymentFailed then :payment_required
        when MemberImport::Importer::QuoteChanged then :conflict
        else :unprocessable_content
        end
      end
    end
  end
end
