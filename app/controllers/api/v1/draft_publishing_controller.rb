# frozen_string_literal: true

module Api
  module V1
    # Publishes or schedules a saved draft to one account. Takes
    # social_account_id, or the older LinkedIn integration_id + author_type.
    class DraftPublishingController < BaseController
      before_action :set_draft
      before_action :authorize_draft
      before_action :set_social_account

      # POST /api/v1/workspaces/:workspace_id/drafts/:draft_id/publish_now
      def publish_now
        event = compose(scheduled_for: nil)
        return unless event

        render json: { data: { calendar_event_id: event.id, status: "publishing" } }, status: :created
      end

      # POST /api/v1/workspaces/:workspace_id/drafts/:draft_id/schedule
      # scheduled_for: an ISO 8601 time, or "next_open_slot" (also accepted as
      # at: "next_open_slot") for the first open posting slot (spec 12.3).
      def schedule
        requested = params[:at].presence || params[:scheduled_for].presence
        return render_error("scheduled_for is required") if requested.blank?

        event = slot_booking(requested) { compose(scheduled_for: scheduled_time(requested, [@social_account_id])) }
        return unless event

        render json: { data: { calendar_event_id: event.id, scheduled_for: event.scheduled_for },
                       meta: { warnings: @composer.warnings } }, status: :created
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
      end

      private

      def set_draft
        @draft = current_workspace.drafts.find(params[:draft_id] || params[:id])
      end

      def authorize_draft
        authorize @draft
      end

      def set_social_account
        if params[:social_account_id].present?
          @social_account_id = params[:social_account_id]
        elsif params[:integration_id].present?
          @social_account_id = linkedin_account_for(params[:integration_id])&.id
          render_error("LinkedIn account not found or inactive") unless @social_account_id
        else
          render_error("social_account_id is required")
        end
      end

      def linkedin_account_for(integration_id)
        integration = current_workspace.integrations.active_integrations.by_platform("linkedin")
                                       .find_by(id: integration_id)
        return unless integration

        ::Social::AccountSync.new(integration).linkedin_from_settings
        settings = integration.platform_settings || {}
        key = params[:author_type] == "organization" ? "selected_organization_id" : "linkedin_user_id"
        settings[key].presence && integration.social_accounts.status_active.find_by(external_id: settings[key].to_s)
      end

      # Sends the draft's version for the network of the chosen account.
      def compose(scheduled_for:)
        platform = current_workspace.social_accounts.find_by(id: @social_account_id)&.platform
        version = @draft.version_for(platform)
        media_items = attachments(version)
        return if performed?

        @composer = ::Social::Composer.new(workspace: current_workspace, user: current_user)
        @composer.call(
          account_ids: [@social_account_id],
          content: version[:content],
          scheduled_for: scheduled_for,
          media_items: media_items,
          campaign: @draft.workspace_campaign,
          versions: platform ? { platform => version.slice(:replies, :alt_text, :title, :visibility, :made_for_kids, :thumbnail_asset_id) } : {},
          link_settings: @draft.link_settings.presence
        ).first
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
        nil
      end

      # The draft's files for this network, or the one file the request names.
      def attachments(version)
        return [{ "asset_id" => current_workspace.assets.find(params[:media_asset_id]).id }] if params[:media_asset_id].present?

        items = version[:media_items]
        return items if current_workspace.assets.where(id: ::Social::MediaList.asset_ids(items)).count == items.size

        render_error("A file attached to this draft was removed.", code: "invalid_post")
      end
    end
  end
end
