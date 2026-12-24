# frozen_string_literal: true

# The Feed (spec 6, 12.1): what the team is cleared to share, the queue of
# items waiting for an admin, and clipping. Every rule lives in Feed::Items so
# the Avatar and the MCP behave the same.
module Api
  module V1
    class FeedItemsController < BaseController
      require_module :feed

      skip_after_action :verify_policy_scoped
      before_action :set_item, only: %i[show approve dismiss restore pin unpin image]

      # GET /v1/workspaces/:workspace_id/feed_items?status=approved|pending|dismissed&source=team|rss|clip
      def index
        authorize FeedItem.new(workspace: current_workspace)
        items = visible_items.from_source(params[:source]).includes(:submitted_by, :approved_by, image_attachment: :blob)
        # Pinned items first on the Feed tab (6.3), then newest.
        items = items.order(Arel.sql("feed_items.pinned_at DESC NULLS LAST")) if params[:status].in?([nil, "", "approved"])
        render_feed_page(items.newest_first)
      end

      # GET /v1/workspaces/:workspace_id/feed_items/:id
      def show
        authorize @item
        render_item(@item)
      end

      # POST /v1/workspaces/:workspace_id/feed_items  { feed_item: { url, quote?, note? } }
      def create
        authorize FeedItem.new(workspace: current_workspace)
        attrs = clip_params
        item = feed.clip!(url: attrs[:url], quote: attrs[:quote], note: attrs[:note],
                          origin: attrs[:origin] == "extension" ? "extension" : "app",
                          page_metadata: attrs[:page_metadata])
        track("feed_item_clipped", origin: item.clip_origin, auto_approved: item.approved?,
                                   has_quote: attrs[:quote].present?, has_note: attrs[:note].present?,
                                   has_image: item.image_source_url.present?)
        render_item(item, status: :created)
      rescue ::Feed::Items::Duplicate => e
        render_duplicate(e)
      rescue ::Feed::Items::Invalid => e
        render_error(e.message, code: "invalid", status: :unprocessable_content)
      end

      # POST /v1/workspaces/:workspace_id/feed_items/preview  { url }
      def preview
        authorize FeedItem.new(workspace: current_workspace), :preview?
        result = feed.preview(params[:url] || params.dig(:feed_item, :url))
        preview = result[:preview]
        existing = result[:existing]
        render json: {
          data: {
            type: "link_preview",
            attributes: {
              url: preview.url, canonical_url: preview.canonical_url, title: preview.title,
              site_name: preview.site_name, description: preview.description, image_url: preview.image_url,
              existing_item_id: existing&.id, existing_status: existing&.status
            }
          }
        }
      rescue ::Feed::Items::Invalid => e
        render_error(e.message, code: "unreadable", status: :unprocessable_content)
      end

      # POST /v1/workspaces/:workspace_id/feed_items/:id/approve
      def approve
        authorize @item
        waiting = @item.minutes_waiting
        feed.approve!(@item)
        track("feed_item_approved", source_type: @item.source_type, minutes_waiting: waiting)
        render_item(@item)
      end

      # POST /v1/workspaces/:workspace_id/feed_items/:id/dismiss
      def dismiss
        authorize @item
        waiting = @item.minutes_waiting
        feed.dismiss!(@item)
        track("feed_item_dismissed", source_type: @item.source_type, minutes_waiting: waiting)
        render_item(@item)
      end

      # POST /v1/workspaces/:workspace_id/feed_items/:id/restore
      def restore
        authorize @item
        render_item(feed.restore!(@item))
      rescue ::Feed::Items::Duplicate => e
        render_duplicate(e)
      rescue ::Feed::Items::Invalid => e
        render_error(e.message, code: "invalid", status: :unprocessable_content)
      end

      # POST /v1/workspaces/:workspace_id/feed_items/:id/pin
      def pin
        authorize @item
        render_item(feed.pin!(@item))
      rescue ::Feed::Items::Invalid => e
        render_error(e.message, code: "invalid", status: :unprocessable_content)
      end

      # DELETE /v1/workspaces/:workspace_id/feed_items/:id/pin
      def unpin
        authorize @item
        render_item(feed.unpin!(@item))
      end

      # GET /v1/workspaces/:workspace_id/feed_items/:id/image?size=card
      def image
        authorize @item
        attachment = params[:size] == "card" && @item.card_image.attached? ? @item.card_image : @item.image
        return render_error("This item has no picture.", code: "image_unavailable", status: :not_found) unless attachment.attached?

        expires_in 1.hour, public: false
        send_data attachment.download, type: attachment.content_type, disposition: "inline"
      end

      private

      def feed
        @feed ||= ::Feed::Items.new(workspace: current_workspace, user: current_user)
      end

      def set_item
        @item = current_workspace.feed_items.find(params[:id])
      end

      def admin?
        FeedItemPolicy.new(current_user, FeedItem.new(workspace: current_workspace)).approve?
      end

      # Approved items for everyone; waiting items for admins, and only one's own
      # clips for anyone else; dismissed items (for restoring) for admins.
      def visible_items
        scope = current_workspace.feed_items
        case params[:status]
        when "pending" then admin? ? scope.pending : scope.pending.where(submitted_by_id: current_user.id)
        when "dismissed" then admin? ? scope.dismissed.where(dismissed_at: FeedItem::RESTORE_WINDOW.ago..) : scope.none
        else scope.approved
        end
      end

      def render_feed_page(collection)
        pagy, records = paginate(collection)
        events = FeedItemSerializer.events_for(records)
        context = { events: events, summaries: ::PostPreviews::Summary.for(events.values),
                    automated: FeedItemSerializer.automation_posts(records) }
        render json: { data: FeedItemSerializer.new(records, params: context).serializable_hash[:data],
                       meta: pagination_meta(pagy).merge(counts: counts) }
      end

      # The numbers the page's state sentence and tabs show (6.2).
      def counts
        approved = current_workspace.feed_items.approved
        pending = current_workspace.feed_items.pending
        pending = pending.where(submitted_by_id: current_user.id) unless admin?
        approved_by_type = approved.group(:source_type).count
        pending_by_type = pending.group(:source_type).count
        {
          approved: approved.count,
          pending: pending.count,
          by_source: FeedItem::SOURCE_FILTERS.transform_values { |types| approved_by_type.values_at(*types).sum(&:to_i) },
          # The side column's source list (6.1): items and waiting, per kind of source.
          by_source_type: FeedItem::SOURCE_TYPES.index_with do |type|
            { approved: approved_by_type[type].to_i, pending: pending_by_type[type].to_i }
          end,
          clipped_this_week: approved.where(source_type: "clip", created_at: 1.week.ago..).count
        }
      end

      def render_item(item, status: :ok)
        render json: { data: FeedItemSerializer.new(item.reload).serializable_hash[:data] }, status: status
      end

      def render_duplicate(error)
        render_error(error.message, code: "duplicate", status: :conflict,
                                    details: { existing_id: error.item.id, existing_status: error.item.status })
      end

      def clip_params
        source = params[:feed_item].presence || params
        source.permit(:url, :quote, :note, :origin, page_metadata: %i[title description site_name image_url image_alt canonical_url])
      end

      def track(event, **properties)
        ProductEvent.capture(event, user: current_user, workspace: current_workspace, properties: properties)
      end
    end
  end
end
