# frozen_string_literal: true

module Api
  module V1
    class CalendarEventsController < BaseController
      RECURRENCE_SCOPES = %w[this this_and_future all].freeze
      SERIES_BEING_PUBLISHED = "A post in this series is being published. Wait until it finishes, then delete."

      # Raised inside the delete transaction when a post it would remove is going out.
      class PostLocked < StandardError; end

      before_action :set_calendar_event, only: %i[show update destroy retry retry_thumbnail]

      # Skip policy_scope — events are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/calendar_events
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        events = current_workspace.calendar_events.includes(
          :user, :assigned_to, :campaign, :recurrence_series, :social_account, :scheduled_engagements
        )

        events = events.by_platform(params[:platform]) if params[:platform].present?
        events = events.by_status(params[:status]) if params[:status].present?
        events = events.by_user(params[:user_id]) if params[:user_id].present?
        events = events.where(campaign_id: params[:campaign_id]) if params[:campaign_id].present?

        events = events.in_range(params[:start_date], params[:end_date]) if params[:start_date].present? && params[:end_date].present?

        # id breaks ties, so posts at the same time keep their place across pages.
        events = events.order(scheduled_for: :asc, id: :asc)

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

        problem = event_edit(nil).problem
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

        return if @calendar_event.recurrence_series_id.present? && !valid_recurrence_scope?

        if @calendar_event.status_publishing? || @calendar_event.status_processing?
          return render_error(::Social::EventEdit::BEING_PUBLISHED,
                              code: "post_locked")
        end

        edit = event_edit(@calendar_event)
        problem = edit.problem
        return render_error(problem) if problem

        warnings = update_window_warnings
        update_params = edit.attributes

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

        ::Posting::Telemetry.scheduled_outside(warnings, workspace: current_workspace, user: current_user)
        render_resource(@calendar_event.reload, CalendarEventSerializer,
                        include: [:campaign], meta: { warnings: warnings })
      end

      # POST /api/v1/workspaces/:workspace_id/calendar_events/:id/retry
      # Sends a failed post again, now.
      def retry
        authorize @calendar_event, :update?
        account = @calendar_event.social_account
        return render_error("Only a failed post to a connected account can be retried.") unless account && @calendar_event.status_failed?
        return forbidden unless account.usable_by?(current_user)

        claimed = CalendarEvent.where(id: @calendar_event.id, status: :failed).update_all(status: :scheduled, publish_error: nil,
                                                                                          scheduled_for: Time.current)
        return render_error("This post has already been retried.") if claimed.zero?

        ::Social::Dispatcher.publish_now(@calendar_event)

        render_resource(@calendar_event.reload, CalendarEventSerializer)
      end

      def retry_thumbnail
        authorize @calendar_event, :update?
        return forbidden unless @calendar_event.platform == "youtube" && @calendar_event.social_account&.usable_by?(current_user)

        ::Social::Publishers::Youtube.new(@calendar_event).retry_thumbnail
        render_resource(@calendar_event.reload, CalendarEventSerializer)
      rescue ::Social::PublishError => e
        render_error(e.message)
      end

      # DELETE /api/v1/workspaces/:workspace_id/calendar_events/:id
      def destroy
        authorize @calendar_event

        recurring = @calendar_event.recurrence_series_id.present?
        return if recurring && !valid_recurrence_scope?

        # Every post the delete removes is locked and checked, so none that is
        # going out (or starts to while this runs) loses its record.
        ActiveRecord::Base.transaction do
          affected = recurring ? bulk_scope_relation(@calendar_event) : current_workspace.calendar_events.where(id: @calendar_event.id)
          locked = affected.lock.pluck(:status).intersect?(%w[publishing processing])
          raise PostLocked, (recurring ? SERIES_BEING_PUBLISHED : ::Social::EventEdit::BEING_PUBLISHED) if locked

          recurring ? destroy_recurring(@calendar_event) : @calendar_event.destroy!
        end

        render json: { message: "Calendar event deleted successfully." }, status: :ok
      rescue PostLocked => e
        render_error(e.message, code: "post_locked")
      end

      private

      def set_calendar_event
        @calendar_event = current_workspace.calendar_events.find(params[:id])
      end

      # The outside-posting-window rule (spec 8.5) for a post that publishes to
      # an account. Raises Posting::WindowCheck::Refused when the policy refuses.
      def window_warnings(times:, account_id:)
        return [] if account_id.blank?

        times = times.map { |time| time.is_a?(String) ? Time.zone.parse(time) : time }
        [::Posting::WindowCheck.new(workspace: current_workspace, user: current_user)
                               .call(times: times, account_ids: [account_id])].compact
      end

      # An edit is checked when it gives a publishing post a new time or account.
      def update_window_warnings
        changes = calendar_event_params
        account_id = changes.key?(:social_account_id) ? changes[:social_account_id].presence : @calendar_event.social_account_id
        time = changes[:scheduled_for].present? ? Time.zone.parse(changes[:scheduled_for].to_s) : @calendar_event.scheduled_for
        moved = time && @calendar_event.scheduled_for && time.beginning_of_minute != @calendar_event.scheduled_for.beginning_of_minute
        return [] unless moved || account_id != @calendar_event.social_account_id

        window_warnings(times: [time], account_id: account_id)
      end

      def event_edit(event)
        ::Social::EventEdit.new(workspace: current_workspace, user: current_user, event: event,
                                changes: calendar_event_params)
      end

      def update_series(update_params) # rubocop:disable Naming/PredicateMethod -- false means it already rendered
        bulk_names = %w[title content thread_replies platform assigned_to_id status social_account_id media_asset_id media_items]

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
        # update_all skips the model keeping the files in step, so the edited
        # event's own values go to every occurrence.
        if bulk_fields.keys.intersect?(%w[media_asset_id media_items])
          bulk_fields = bulk_fields.merge(preview.attributes.slice("media_asset_id", "media_items", "publishing_alt_text"))
        end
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
        locked = relation.where.not(social_account_id: nil).where(status: %i[publishing processing published])
        locked = locked.or(relation.where.not(publishing_state: {}))
        # Nor does a thread that is partly on X take new text.
        if fields.keys.intersect?(%w[content thread_replies social_account_id media_asset_id media_items])
          locked = locked.or(relation.where("calendar_events.thread_post_ids <> '[]'::jsonb")
                                     .where.not(id: preview.id))
        end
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
        warnings = window_warnings(times: [event.scheduled_for], account_id: event.social_account_id)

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
          ::Posting::Telemetry.scheduled_outside(warnings, workspace: current_workspace, user: current_user)
          render_resource(event, CalendarEventSerializer, status: :created, meta: { warnings: warnings })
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

        warnings = window_warnings(times: datetimes, account_id: shared_attrs["social_account_id"])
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
        ::Posting::Telemetry.scheduled_outside(warnings, workspace: current_workspace, user: current_user)
        render_resource(first_event.reload, CalendarEventSerializer, status: :created, meta: { warnings: warnings })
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

      # Renders the error and returns false unless recurrence_scope is one of RECURRENCE_SCOPES.
      def valid_recurrence_scope?
        if recurrence_scope.blank?
          render json: { error: { code: "missing_recurrence_scope", message: "recurrence_scope is required for recurring events" } },
                 status: :unprocessable_content
          return false
        end
        return true if RECURRENCE_SCOPES.include?(recurrence_scope)

        render json: { error: { code: "invalid_recurrence_scope",
                                message: "recurrence_scope must be one of: #{RECURRENCE_SCOPES.join(", ")}." } },
               status: :unprocessable_content
        false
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
          :title, :content, :publishing_alt_text, :platform, :scheduled_for,
          :campaign_id, :assigned_to_id, :status, :social_account_id, :media_asset_id,
          youtube_options: %i[visibility made_for_kids thumbnail_asset_id], thread_replies: [], media_items: %i[asset_id alt_text],
          link_settings: ::ShortLinks::Plan::PERMITTED,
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
