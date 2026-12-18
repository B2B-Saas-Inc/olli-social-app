# frozen_string_literal: true

module Api
  module V1
    class DraftsController < BaseController
      class UnknownFields < StandardError; end

      before_action :set_draft, only: %i[show update destroy]

      # Say which fields were not understood, rather than dropping them unsaid.
      rescue_from UnknownFields do |error|
        render_error(error.message, status: :unprocessable_content, code: "unknown_fields")
      end

      # Skip policy_scope — drafts are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/drafts
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        drafts = current_workspace.drafts.includes(:user, :campaign)

        drafts = drafts.by_user(params[:user_id]) if params[:user_id].present?
        drafts = drafts.by_platform(params[:platform]) if params[:platform].present?
        drafts = drafts.by_campaign(params[:campaign_id]) if params[:campaign_id].present?
        drafts = drafts.search_content(params[:q]) if params[:q].present?
        # approval=waiting: the drafts waiting for this person's decision.
        if params[:approval] == "waiting"
          drafts = drafts.awaiting_decision_by(current_user, admin: current_membership&.role_admin? || current_user.superadmin?)
                         .includes(:agent_run, :automation_run)
        end

        drafts = drafts.order(updated_at: :desc)

        # The page's state sentence counts the whole list, not one page of it.
        # Approvals names each draft's author.
        render_paginated(drafts, DraftSerializer, meta: { scheduled_count: drafts.scheduled.count },
                                                  **(params[:approval] == "waiting" ? { include: [:user] } : {}))
      end

      # GET /api/v1/workspaces/:workspace_id/drafts/:id
      def show
        authorize @draft
        render_resource(@draft, DraftSerializer, include: %i[user campaign])
      end

      # POST /api/v1/workspaces/:workspace_id/drafts
      def create
        draft = current_workspace.drafts.build(draft_params)
        draft.user = current_user
        authorize draft
        if @newsletter_key
          page = newsletter_accounts.find { |account| account.id == params[:newsletter_account_id] }
          return forbidden unless page && draft.platform == "linkedin"

          draft.newsletter_key_id = @newsletter_key.id
          draft.newsletter_account_id = page.id
        end

        if draft.save
          # PostHog tracking
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "draft_created",
            properties: {
              workspace_id: current_workspace.id,
              platform: draft.platform
            }
          )

          render_resource(draft, DraftSerializer, status: :created)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Draft creation failed.",
              details: draft.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/drafts/:id
      def update
        authorize @draft

        if @draft.update(draft_params)
          render_resource(@draft, DraftSerializer)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: @draft.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/drafts/:id
      def destroy
        authorize @draft
        @draft.destroy!
        render json: { message: "Draft deleted successfully." }, status: :ok
      end

      private

      def set_draft
        drafts = current_workspace.drafts
        drafts = drafts.where(newsletter_key_id: @newsletter_key.id) if @newsletter_key
        @draft = drafts.find(params[:id])
      end

      def draft_params
        return params.require(:draft).permit(:platform, :content) if @newsletter_key
        return params.require(:draft).permit(:content, variants: { linkedin: [:content] }) if @draft&.newsletter_key_id

        draft = params.require(:draft)
        fields = %i[content platform campaign_id media_asset_id fit_media_sizes]
        nested = {
          link_settings: ::ShortLinks::Plan::PERMITTED, media_items: %i[asset_id alt_text],
          variants: SocialAccount::PLATFORMS.index_with do
            [:content, :alt_text, :media_asset_id, :size_asset_id, :title, :visibility, :made_for_kids, :thumbnail_asset_id,
             { replies: [], media_items: %i[asset_id alt_text] }]
          end
        }

        unknown = draft.keys - [*fields, *nested.keys].map(&:to_s)
        raise UnknownFields, "Unknown draft fields: #{unknown.sort.join(", ")}." if unknown.any?

        draft.permit(*fields, nested)
      end
    end
  end
end
