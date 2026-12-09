# frozen_string_literal: true

module Api
  module V1
    # RSS items as Studio fills templates from them: the fields a {{token}} can
    # name, and each item's picture served from the API so the canvas stays
    # exportable. Never fetches an address the browser sends: only an item's
    # stored image, through Studio::FeedImage.
    class StudioFeedItemsController < BaseController
      require_module :studio
      require_feature :studio

      MAX_PER_PAGE = 50

      # GET /v1/workspaces/:workspace_id/studio/feed_items?feed_id=&per_page=
      # Newest first; an item without a date sorts after those with one.
      def index
        authorize RssFeedItem.new(workspace: current_workspace), :index?
        items = policy_scope(current_workspace.rss_feed_items)
                .includes(:rss_feed, studio_image_attachment: :blob)
                .order(Arel.sql("published_at DESC NULLS LAST, created_at DESC"))
        items = items.where(rss_feed_id: params[:feed_id]) if params[:feed_id].present?
        per_page = params.fetch(:per_page, 20).to_i.clamp(1, MAX_PER_PAGE)

        render json: { data: StudioFeedItemSerializer.new(items.limit(per_page)).serializable_hash[:data] }
      end

      # GET /v1/workspaces/:workspace_id/studio/feed_items/:id/image
      def image
        item = current_workspace.rss_feed_items.find(params[:id])
        authorize item, :show?
        blob = ::Studio::FeedImage.new(item).blob

        expires_in 1.hour, public: false
        send_data blob.download, type: blob.content_type, disposition: "inline"
      rescue ::Studio::FeedImage::Unavailable => e
        render_error(e.message, status: :not_found, code: "IMAGE_UNAVAILABLE")
      end
    end
  end
end
