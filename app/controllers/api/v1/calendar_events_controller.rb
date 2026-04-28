# frozen_string_literal: true

module Api
  module V1
    class CalendarEventsController < BaseController
      before_action :set_calendar_event, only: [:show, :update, :destroy]

      # Skip policy_scope — events are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/calendar_events
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        events = current_workspace.calendar_events.includes(:user, :assigned_to, :campaign, :recurrence_series)

        events = events.by_platform(params[:platform]) if params[:platform].present?
        events = events.by_status(params[:status]) if params[:status].present?
        events = events.by_user(params[:user_id]) if params[:user_id].present?
        events = events.where(campaign_id: params[:campaign_id]) if params[:campaign_id].present?

        if params[:start_date].present? && params[:end_date].present?
          events = events.in_range(params[:start_date], params[:end_date])
        end

        events = events.order(scheduled_for: :asc)

        render_paginated(events, CalendarEventSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/calendar_events/:id
      def show
        authorize @calendar_event
        render_resource(@calendar_event, CalendarEventSerializer, include: [:user, :assigned_to, :campaign])
      end

      # POST /api/v1/workspaces/:workspace_id/calendar_events
      def create
        authorize CalendarEvent.new(workspace: current_workspace), :create?, policy_class: CalendarEventPolicy

        if calendar_event_params[:recurrence].present?
          create_recurring
        else
          create_single
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/calendar_events/:id
      def update
        authorize @calendar_event

        if @calendar_event.recurrence_series_id.present? && recurrence_scope.blank?
          return render json: {
            error: { code: "missing_recurrence_scope",
                     message: "recurrence_scope is required for recurring events" }
          }, status: :unprocessable_entity
        end

        update_params = calendar_event_params.except(:recurrence).to_h

        if @calendar_event.recurrence_series_id.present?
          bulk_fields   = update_params.slice("title", "content", "platform", "assigned_to_id", "status")
          single_fields = update_params.except("title", "content", "platform", "assigned_to_id", "status")

          scope_relation = bulk_scope_relation(@calendar_event)

          original_assigned_to_id = @calendar_event.assigned_to_id
          new_assigned_to_id      = update_params["assigned_to_id"]

          scope_relation.update_all(bulk_fields) if bulk_fields.any?
          @calendar_event.update!(single_fields) if single_fields.any?

          if new_assigned_to_id.present? &&
             new_assigned_to_id != original_assigned_to_id.to_s &&
             new_assigned_to_id != current_user.id.to_s
            @calendar_event.reload
            notify_assignee(@calendar_event)
          end
        elsif @calendar_event.update(update_params)
          if @calendar_event.status_published? && @calendar_event.saved_change_to_status?
            PosthogService.track_post_published(
              user: current_user,
              workspace: current_workspace,
              platform: @calendar_event.platform
            )
          end

          notify_assignee(@calendar_event) if @calendar_event.saved_change_to_assigned_to_id?
        else
          return render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: @calendar_event.errors.full_messages
            }
          }, status: :unprocessable_entity
        end

        render_resource(@calendar_event.reload, CalendarEventSerializer,
                        include: [:campaign])
      end

      # DELETE /api/v1/workspaces/:workspace_id/calendar_events/:id
      def destroy
        authorize @calendar_event

        if @calendar_event.recurrence_series_id.present?
          if recurrence_scope.blank?
            return render json: {
              error: { code: "missing_recurrence_scope",
                       message: "recurrence_scope is required for recurring events" }
            }, status: :unprocessable_entity
          end

          destroy_recurring(@calendar_event)
        else
          @calendar_event.destroy!
        end

        render json: { message: "Calendar event deleted successfully." }, status: :ok
      end

      private

      def set_calendar_event
        @calendar_event = current_workspace.calendar_events.find(params[:id])
      end

      def create_single
        event = current_workspace.calendar_events.build(calendar_event_params.except(:recurrence))
        event.user = current_user

        if event.save
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "content_scheduled",
            properties: {
              workspace_id: current_workspace.id,
              platform: event.platform,
              scheduled_for: event.scheduled_for&.iso8601,
              is_recurring: false
            }
          )

          notify_assignee(event)
          render_resource(event, CalendarEventSerializer, status: :created)
        else
          render json: {
            error: { code: "unprocessable_entity", message: "Calendar event creation failed.",
                     details: event.errors.full_messages }
          }, status: :unprocessable_entity
        end
      end

      def create_recurring
        series = current_workspace.recurrence_series.build(calendar_event_params[:recurrence].to_h)

        unless series.valid?
          return render json: {
            error: { code: "invalid_recurrence", message: "Invalid recurrence configuration.",
                     details: series.errors.full_messages }
          }, status: :unprocessable_entity
        end

        scheduled_for = Time.zone.parse(calendar_event_params[:scheduled_for].to_s).utc

        if series.end_type == "by_date" && series.ends_on < scheduled_for.to_date
          return render json: {
            error: { code: "invalid_recurrence",
                     message: "ends_on must be on or after the first event date." }
          }, status: :unprocessable_entity
        end

        datetimes = RecurrenceExpansionService.new(series, scheduled_for).call

        shared_attrs = calendar_event_params.except(:recurrence, :scheduled_for).to_h
                                            .merge(user_id: current_user.id,
                                                   workspace_id: current_workspace.id)

        first_event = nil
        saved_count = 0

        ActiveRecord::Base.transaction do
          series.save!

          datetimes.each_with_index do |dt, idx|
            event = CalendarEvent.new(
              shared_attrs.merge(scheduled_for: dt, recurrence_series_id: series.id, occurrence_index: idx)
            )
            event.save!
            first_event = event if idx.zero?
            saved_count += 1
          end
        end

        PosthogService.capture(
          distinct_id: current_user.id,
          event: "content_scheduled",
          properties: {
            workspace_id: current_workspace.id,
            platform: first_event.platform,
            scheduled_for: first_event.scheduled_for&.iso8601,
            is_recurring: true,
            occurrence_count: saved_count
          }
        )

        notify_assignee(first_event)
        render_resource(first_event.reload, CalendarEventSerializer, status: :created)
      rescue ActiveRecord::RecordInvalid => e
        render json: {
          error: { code: "unprocessable_entity", message: "Calendar event creation failed.",
                   details: [e.message] }
        }, status: :unprocessable_entity
      end

      def destroy_recurring(event)
        series = event.recurrence_series

        case recurrence_scope
        when "this"
          event.destroy!
        when "all"
          series.destroy
        when "this_and_future"
          has_past = series.calendar_events
                           .where("occurrence_index < ?", event.occurrence_index)
                           .exists?

          if has_past
            ActiveRecord::Base.transaction do
              series.calendar_events
                    .where("occurrence_index >= ?", event.occurrence_index)
                    .delete_all

              series.calendar_events
                    .where("occurrence_index < ?", event.occurrence_index)
                    .update_all(recurrence_series_id: nil, occurrence_index: nil)

              series.destroy
            end
          else
            series.destroy
          end
        end
      end

      def recurrence_scope
        params[:recurrence_scope]
      end

      def bulk_scope_relation(event)
        series = event.recurrence_series
        case recurrence_scope
        when "this"
          series.calendar_events.where(id: event.id)
        when "this_and_future"
          series.calendar_events.where("occurrence_index >= ?", event.occurrence_index)
        when "all"
          series.calendar_events
        end
      end

      def calendar_event_params
        params.require(:calendar_event).permit(
          :title, :content, :platform, :scheduled_for,
          :campaign_id, :assigned_to_id, :status,
          recurrence: [:frequency, :interval, :end_type, :occurrences, :ends_on, days_of_week: []]
        )
      end

      def notify_assignee(event)
        return unless event.assigned_to_id.present?
        return if event.assigned_to_id == current_user.id

        NotificationService.new(workspace: current_workspace).notify(
          user: event.assigned_to,
          notification_type: "content_published",
          title: "You've been assigned a calendar event",
          body: "#{current_user.display_name || current_user.email} assigned you to '#{event.title}'.",
          link: "/calendar/#{event.id}",
          metadata: { calendar_event_id: event.id, assigned_by_id: current_user.id }
        )
      rescue StandardError => e
        Rails.logger.error("[CalendarEvents] Failed to send assignment notification: #{e.message}")
      end
    end
  end
end
