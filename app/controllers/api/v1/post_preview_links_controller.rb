# frozen_string_literal: true

module Api
  module V1
    # The link that lets anyone without an account see one post's preview.
    # Whoever may edit the post may make or revoke it.
    class PostPreviewLinksController < BaseController
      before_action :set_event

      # GET .../calendar_events/:id/preview_link
      def show
        link = @event.post_preview_links.active.first
        render json: { data: link && serialize(link) }
      end

      # POST .../calendar_events/:id/preview_link
      def create
        link = @event.post_preview_links.active.first
        return render json: { data: serialize(link) } if link

        link = PostPreviewLink.active_for(@event, created_by: current_user)
        render json: { data: serialize(link) }, status: :created
      end

      # DELETE .../calendar_events/:id/preview_link
      def destroy
        @event.post_preview_links.active.find_each(&:revoke!)
        head :no_content
      end

      private

      def set_event
        @event = current_workspace.calendar_events.find(params[:id])
        authorize @event, :update?, policy_class: CalendarEventPolicy
      end

      def serialize(link)
        { token: link.token, url: link.url, created_at: link.created_at.iso8601 }
      end
    end
  end
end
