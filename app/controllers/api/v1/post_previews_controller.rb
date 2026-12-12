# frozen_string_literal: true

module Api
  module V1
    # What a post will look like in its network's feed, for the people who can
    # see it in the calendar.
    class PostPreviewsController < BaseController
      # GET /v1/workspaces/:workspace_id/calendar_events/:id/preview
      def show
        event = current_workspace.calendar_events.find(params[:id])
        authorize event, :show?, policy_class: CalendarEventPolicy

        render json: { data: ::PostPreviews::Presenter.new(event).as_json }
      end
    end
  end
end
