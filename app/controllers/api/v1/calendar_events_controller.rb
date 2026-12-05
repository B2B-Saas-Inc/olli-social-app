# frozen_string_literal: true

module Api
  module V1
    class CalendarEventsController < BaseController
      before_action :set_calendar_event, only: %i[show update destroy retry]

      # Skip policy_scope — events are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/calendar_events
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        events = current_workspace.calendar_events.includes(:user, :assigned_to, :campaign, :recurrence_series, :social_account)

        events = events.by_platform(params[:platform]) if params[:platform].present?
        events = events.by_status(params[:status]) if params[:status].present?
        events = events.by_user(params[:user_id]) if params[:user_id].present?
        events = events.where(campaign_id: params[:campaign_id]) if params[:campaign_id].present?

        events = events.in_range(params[:start_date], params[:end_date]) if params[:start_date].present? && params[:end_date].present?

        events = events.order(scheduled_for: :asc)

        render_paginated(events, CalendarEventSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/calendar_events/:id
      def show
        authorize @calendar_event
        render_resource(@calendar_event, CalendarEventSerializer, include: %i[campaign])
      end

      # POST /api/v1/workspaces/:workspace_id/calendar_events
      def create
        authorize CalendarEvent.new(workspace: current_workspace), :create?, policy_class: CalendarEventPolicy

        problem = social_params_problem(nil)
        return render_error(problem) if problem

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
          }, status: :unprocessable_content
        end

        return render_error("This post is being published. Wait a moment, then try again.", code: "post_locked") if @calendar_event.status_publishing?

        problem = social_params_problem(@calendar_event)
        return render_error(problem) if problem

        update_params = update_attributes_for(@calendar_event)

        if @calendar_event.recurrence_series_id.present?
          return unless update_series(update_params)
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
          return render_update_failure(@calendar_event.errors.full_messages)
        end

        render_resource(@calendar_event.reload, CalendarEventSerializer,
                        include: [:campaign])
      end

      # POST /api/v1/workspaces/:workspace_id/calendar_events/:id/retry
      # Sends a failed post again, now.
      def retry
        authorize @calendar_event, :update?
        account = @calendar_event.social_account
        return render_error("Only a failed post to a connected account can be retried.") unless account && @calendar_event.status_failed?
        return forbidden unless account.usable_by?(current_user)

        @calendar_event.update_columns(status: CalendarEvent.statuses[:scheduled], publish_error: nil,
                                       scheduled_for: Time.current)
        ::Social::Dispatcher.publish_now(@calendar_event)

        render_resource(@calendar_event.reload, CalendarEventSerializer)
      end

      # DELETE /api/v1/workspaces/:workspace_id/calendar_events/:id
      def destroy
        authorize @calendar_event

        return render_error("This post is being published. Wait a moment, then try again.", code: "post_locked") if @calendar_event.status_publishing?

        if @calendar_event.recurrence_series_id.present?
          if recurrence_scope.blank?
            return render json: {
              error: { code: "missing_recurrence_scope",
                       message: "recurrence_scope is required for recurring events" }
            }, status: :unprocessable_content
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

      # Rules for events that publish to a social account. Returns a message, or nil.
      def social_params_problem(event)
        incoming = calendar_event_params
        account_id = incoming.key?(:social_account_id) ? incoming[:social_account_id].presence : event&.social_account_id

        if incoming[:media_asset_id].present? && !current_workspace.assets.exists?(id: incoming[:media_asset_id])
          return "That file is not in this workspace."
        end
        return if account_id.blank? && !event&.auto_publish?

        if event&.status_published? && publishing_fields_changed?(event)
          return "This post is already live. Its content, account and time cannot change."
        end
        return unless publishing_fields_changed?(event)

        account_problem(event, account_id) || schedule_problem(event, incoming, account_id)
      end

      # Editing what goes out under an account needs the right to post as it,
      # both for whoever edits and for the creator the post is sent on behalf of.
      def account_problem(event, account_id)
        target = account_id && current_workspace.social_accounts.find_by(id: account_id)
        return "That account is not available." if account_id && !target

        blocked = [event&.social_account, target].compact.find { |account| !account.usable_by?(current_user) }
        return "You cannot change posts for #{blocked.name}." if blocked
        return unless target && event && !target.usable_by?(event.user)

        "The person who created this event cannot post as #{target.name}."
      end

      def schedule_problem(event, incoming, account_id)
        return if account_id.blank?
        return unless event.nil? || time_changed?(event) || !event.auto_publish?

        value = incoming[:scheduled_for].presence || event&.scheduled_for
        time = value && Time.zone.parse(value.to_s)
        "Pick a time in the future." if time.nil? || time < 1.minute.ago
      rescue ArgumentError
        "That date and time is not valid."
      end

      def publishing_fields_changed?(event)
        incoming = calendar_event_params
        return true unless event

        %i[content platform social_account_id media_asset_id].any? do |field|
          incoming.key?(field) && incoming[field].to_s != event.public_send(field).to_s
        end || time_changed?(event)
      end

      # Compared to the minute: date inputs drop seconds.
      def time_changed?(event)
        value = calendar_event_params[:scheduled_for]
        return false if value.blank?

        time = Time.zone.parse(value.to_s)
        time.nil? || time.beginning_of_minute != event.scheduled_for.beginning_of_minute
      rescue ArgumentError
        true
      end

      # The publisher owns the status of posts that publish. A failed post that
      # gets a new time or content goes back in the queue.
      def update_attributes_for(event)
        attributes = calendar_event_params.except(:recurrence).to_h
        will_publish = attributes.key?("social_account_id") ? attributes["social_account_id"].present? : event.auto_publish?
        return attributes unless will_publish || event.auto_publish?

        attributes.delete("status")
        attributes.delete("platform") if will_publish

        if event.auto_publish? ? event.status_failed? && time_changed?(event) : will_publish
          attributes.merge!("status" => "scheduled", "publish_error" => nil)
        end
        attributes
      end

      def update_series(update_params) # rubocop:disable Naming/PredicateMethod -- false means it already rendered
        bulk_names = %w[title content platform assigned_to_id status social_account_id media_asset_id]

        # update_all skips validations, so check the edited event first.
        preview = current_workspace.calendar_events.find(@calendar_event.id)
        preview.assign_attributes(update_params)
        unless preview.valid?
          render_update_failure(preview.errors.full_messages)
          return false
        end

        # Each occurrence that publishes keeps its own send status.
        bulk_names -= %w[status] if preview.auto_publish?
        # An assignee who has since left stays where they are. Only an unchanged
        # one gets this far without being an active member.
        bulk_names -= %w[assigned_to_id] if preview.assigned_to_id && !preview.assignee_active_member?
        bulk_fields = update_params.slice(*bulk_names)
        single_fields = update_params.except(*bulk_names)

        scope_relation = bulk_scope_relation(@calendar_event)
        original_assigned_to_id = @calendar_event.assigned_to_id
        new_assigned_to_id      = update_params["assigned_to_id"]

        CalendarEvent.transaction do
          apply_bulk_fields(scope_relation, bulk_fields, preview)
          @calendar_event.reload.update!(single_fields) if single_fields.any?
        end

        if new_assigned_to_id.present? &&
           new_assigned_to_id != original_assigned_to_id.to_s &&
           new_assigned_to_id != current_user.id.to_s
          @calendar_event.reload
          notify_assignee(@calendar_event)
        end
        true
      end

      def apply_bulk_fields(relation, fields, preview)
        return if fields.empty?

        # Occurrences already sent or sending keep what was actually posted.
        locked = relation.where.not(social_account_id: nil).where(status: %i[publishing published])
        relation = relation.where.not(id: locked.select(:id))
        # Past planning entries do not turn into posts.
        if fields["social_account_id"].present?
          relation = relation.where("scheduled_for > ? OR social_account_id IS NOT NULL OR calendar_events.id = ?",
                                    Time.current, preview.id)
        end
        if preview.auto_publish?
          fields = fields.merge("platform" => preview.platform, "integration_id" => preview.integration_id,
                                "author_type" => preview.author_type)
        end
        fields = fields.merge("status" => CalendarEvent.statuses.fetch(fields["status"])) if fields["status"]

        return if relation.update_all(fields).zero?

        BroadcastService.announce_activity(workspace_id: current_workspace.id, event_type: "calendar_event_updated")
      end

      def render_update_failure(details)
        render json: {
          error: { code: "unprocessable_entity", message: details.first || "Update failed.", details: details }
        }, status: :unprocessable_content
      end

      def create_single
        event = current_workspace.calendar_events.build(calendar_event_params.except(:recurrence))
        event.status = :scheduled if event.social_account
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
          }, status: :unprocessable_content
        end
      end

      def create_recurring
        series = current_workspace.recurrence_series.build(calendar_event_params[:recurrence].to_h)

        unless series.valid?
          return render json: {
            error: { code: "invalid_recurrence", message: "Invalid recurrence configuration.",
                     details: series.errors.full_messages }
          }, status: :unprocessable_content
        end

        scheduled_for = Time.zone.parse(calendar_event_params[:scheduled_for].to_s).utc

        if series.end_type == "by_date" && series.ends_on < scheduled_for.to_date
          return render json: {
            error: { code: "invalid_recurrence",
                     message: "ends_on must be on or after the first event date." }
          }, status: :unprocessable_content
        end

        datetimes = RecurrenceExpansionService.new(series, scheduled_for).call

        shared_attrs = calendar_event_params.except(:recurrence, :scheduled_for).to_h
                                            .merge(user_id: current_user.id,
                                                   workspace_id: current_workspace.id)
        shared_attrs["status"] = "scheduled" if shared_attrs["social_account_id"].present?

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
        }, status: :unprocessable_content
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
          :campaign_id, :assigned_to_id, :status, :social_account_id, :media_asset_id,
          recurrence: [:frequency, :interval, :end_type, :occurrences, :ends_on, { days_of_week: [] }]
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
