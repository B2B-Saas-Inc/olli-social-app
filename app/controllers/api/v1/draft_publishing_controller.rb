# frozen_string_literal: true

module Api
  module V1
    # Publishes or schedules a saved draft to one account. Takes
    # social_account_id, or the older LinkedIn integration_id + author_type.
    #
    # An Idempotency-Key header (1 to 255 characters) makes a repeated request
    # return the event it created instead of making another; the same key with a
    # different draft or account answers 409. enforce_min_gap=true, or any
    # API-key request, refuses a post closer than Social::MinGap to another one
    # for the account (409, code min_gap).
    class DraftPublishingController < BaseController
      MAX_IDEMPOTENCY_KEY_LENGTH = 255

      before_action :set_draft
      before_action :authorize_draft
      before_action :set_social_account
      before_action :replay_idempotent_request

      # POST /api/v1/workspaces/:workspace_id/drafts/:draft_id/publish_now
      def publish_now
        event = compose(scheduled_for: nil)
        return unless event

        ::Agents::Approval.mark_scheduled(@draft, user: current_user, scheduled_for: nil)
        render_publish_now(event, status: "publishing")
      end

      # POST /api/v1/workspaces/:workspace_id/drafts/:draft_id/schedule
      # scheduled_for: an ISO 8601 time, or "next_open_slot" (also accepted as
      # at: "next_open_slot") for the first open posting slot (spec 12.3).
      def schedule
        requested = params[:at].presence || params[:scheduled_for].presence
        return render_error("scheduled_for is required") if requested.blank?

        event = slot_booking(requested) { compose(scheduled_for: scheduled_time(requested, [@social_account_id])) }
        return unless event

        ::Agents::Approval.mark_scheduled(@draft, user: current_user, scheduled_for: event.scheduled_for)
        render_schedule(event)
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
      end

      private

      def render_publish_now(event, status:)
        render json: { data: { calendar_event_id: event.id, status: status } }, status: :created
      end

      def render_schedule(event)
        render json: {
          data: { calendar_event_id: event.id, scheduled_for: event.scheduled_for },
          meta: { warnings: @composer&.warnings || [] }
        }, status: :created
      end

      # nil when the header is absent. A header that is present must be 1 to 255
      # characters; anything else is refused here.
      def idempotency_key
        return @idempotency_key if defined?(@idempotency_key)

        raw = request.headers["Idempotency-Key"]
        @idempotency_key = raw
        return @idempotency_key if raw.nil? || (raw.strip.present? && raw.length <= MAX_IDEMPOTENCY_KEY_LENGTH)

        render json: { error: { code: "invalid_idempotency_key",
                                message: "Idempotency-Key must be 1 to #{MAX_IDEMPOTENCY_KEY_LENGTH} characters" } },
               status: :unprocessable_content
        @idempotency_key = nil
      end

      def replay_idempotent_request
        key = idempotency_key
        return if performed? || key.nil?

        existing = current_workspace.calendar_events.find_by(idempotency_key: key)
        replay(existing) if existing
      end

      # Answers a repeated request with the event the first one made. The
      # status shows where the post is now.
      def replay(event)
        if event.draft_id != @draft.id || event.social_account_id != @social_account_id
          return render json: { error: { code: "idempotency_key_conflict",
                                         message: "This Idempotency-Key was used for a different request" } },
                        status: :conflict
        end

        response.set_header("Idempotent-Replay", "true")
        action_name == "schedule" ? render_schedule(event) : render_publish_now(event, status: event.status)
      end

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

        create_events(version, platform, media_items, scheduled_for).first
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
        nil
      rescue ::Social::MinGap::Violation => e
        render json: { error: { code: "min_gap", message: e.message, next_allowed_at: e.next_allowed_at.utc.iso8601 } },
               status: :conflict
        nil
      rescue ActiveRecord::RecordNotUnique
        # Another request with the same key saved first.
        existing = idempotency_key && current_workspace.calendar_events.find_by(idempotency_key: idempotency_key)
        raise unless existing

        replay(existing)
        nil
      end

      # Saves the events. When the minimum gap applies, the account's row is
      # locked for the check and the save, so two requests cannot both pass.
      # A post to publish now is queued by the composer once the lock is released.
      def create_events(version, platform, media_items, scheduled_for)
        composer = @composer = ::Social::Composer.new(workspace: current_workspace, user: current_user)
        arguments = {
          account_ids: [@social_account_id], content: version[:content], scheduled_for: scheduled_for,
          media_items: media_items, link_settings: @draft.link_settings.presence, campaign: @draft.workspace_campaign,
          versions: platform ? { platform => version.slice(:replies, :alt_text, :title, :visibility, :made_for_kids, :thumbnail_asset_id) } : {},
          attributes: { draft_id: @draft.id, idempotency_key: idempotency_key }
        }
        return composer.call(**arguments) unless enforce_min_gap?

        SocialAccount.transaction do
          account = gap_account && SocialAccount.lock.find(gap_account.id)
          if account
            time = scheduled_for ? composer.parse_time(scheduled_for) : Time.current
            ::Social::MinGap.check!(account, time)
          end
          composer.call(**arguments)
        end
      end

      def enforce_min_gap?
        ActiveModel::Type::Boolean.new.cast(params[:enforce_min_gap]) || api_key_request?
      end

      # The chosen account, only when this member may post to it: the check
      # must not tell anyone about posts on an account they cannot use.
      def gap_account
        return @gap_account if defined?(@gap_account)

        @gap_account = ::SocialAccount.destinations_for(current_user, current_workspace).find_by(id: @social_account_id)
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
