# frozen_string_literal: true

module Api
  module V1
    class DraftPublishingController < BaseController
      before_action :set_draft
      before_action :set_integration

      # POST /api/v1/workspaces/:workspace_id/drafts/:draft_id/publish_now
      def publish_now
        authorize @draft
        event = build_calendar_event(scheduled_for: Time.current, status: :published)

        unless event.save
          return render_error("Failed to create publish record", details: event.errors.full_messages)
        end

        PublishLinkedinPostJob.perform_later(event.id)

        render json: { data: { calendar_event_id: event.id, status: "publishing" } }, status: :created
      end

      # POST /api/v1/workspaces/:workspace_id/drafts/:draft_id/schedule
      def schedule
        authorize @draft
        scheduled_for = parse_scheduled_for
        return if performed?

        event = build_calendar_event(scheduled_for: scheduled_for, status: :scheduled)

        unless event.save
          return render_error("Failed to schedule post", details: event.errors.full_messages)
        end

        PublishLinkedinPostJob.set(wait_until: scheduled_for).perform_later(event.id)

        render json: { data: { calendar_event_id: event.id, scheduled_for: scheduled_for } }, status: :created
      end

      private

      def set_draft
        @draft = current_workspace.drafts.find(params[:id])
      end

      def set_integration
        integration_id = params[:integration_id]
        return render_error("integration_id is required", status: :unprocessable_entity) if integration_id.blank?

        @integration = current_workspace.integrations.active_integrations
                         .where(platform: "linkedin")
                         .find_by(id: integration_id)

        render_error("LinkedIn integration not found or inactive", status: :unprocessable_entity) unless @integration
      end

      def parse_scheduled_for
        raw = params[:scheduled_for]
        return render_error("scheduled_for is required", status: :unprocessable_entity) if raw.blank?

        time = Time.zone.parse(raw.to_s)
        return render_error("scheduled_for must be in the future", status: :unprocessable_entity) if time <= Time.current

        time
      rescue ArgumentError
        render_error("scheduled_for is not a valid datetime", status: :unprocessable_entity)
      end

      def build_calendar_event(scheduled_for:, status:)
        current_workspace.calendar_events.build(
          user: current_user,
          integration: @integration,
          campaign: @draft.campaign,
          author_type: params[:author_type],
          content: @draft.content,
          platform: @draft.platform || "linkedin",
          title: @draft.content.truncate(100),
          scheduled_for: scheduled_for,
          status: status
        )
      end
    end
  end
end
