# frozen_string_literal: true

module Api
  module V1
    # The Olli browser extension: LinkedIn analytics, clips to the Feed and
    # Reddit posts.
    # Authentication is via extension token (not JWT) since the extension
    # operates outside the normal browser session.
    class ExtensionController < ActionController::API
      include ErrorResponse

      MAX_SNAPSHOTS = 200
      # How a clip was started (spec 14.2), for the feed_item_clipped event.
      CLIP_ENTRIES = %w[popup page selection image shortcut].freeze

      before_action :authenticate_extension_token!
      before_action :require_feed!, only: :clips

      # POST /api/v1/extension/analytics
      # Receives a batch of analytics snapshots from the extension. A batch is
      # stored whole or not at all, so the extension can simply resend it.
      def analytics
        batch = Array(params.require(:snapshots))
        return render_error("Send at most #{MAX_SNAPSHOTS} snapshots at a time.") if batch.size > MAX_SNAPSHOTS

        ExtensionAnalyticsSnapshot.transaction do
          batch.each { |snapshot| store(snapshot) }
        end

        @extension_token.touch_last_used!

        render json: {
          data: { received: batch.size },
          meta: { processed_at: Time.current }
        }, status: :created
      rescue ActionController::ParameterMissing => e
        render_error(e.message, status: :unprocessable_entity, code: "PARAMETER_MISSING")
      rescue ActiveRecord::RecordInvalid => e
        render_error(e.message, status: :unprocessable_entity, code: "VALIDATION_ERROR")
      end

      # POST /v1/extension/clips  { url, quote, note, image_url, entry, page_metadata }
      # A clip from the extension (spec 14.2). The same service as
      # POST /feed_items: an admin's clip is approved at once, anyone else's
      # waits. The server reads the page itself and uses page_metadata only
      # when it cannot; any picture is fetched and stored here.
      def clips
        attrs = clip_params
        item = feed.clip!(url: attrs[:url], quote: attrs[:quote], note: attrs[:note], origin: "extension",
                          page_metadata: attrs[:page_metadata], image_url: attrs[:image_url])
        @extension_token.touch_last_used!
        PosthogService.capture(
          distinct_id: current_user.id, event: "feed_item_clipped",
          properties: { workspace_id: current_workspace.id, origin: "extension", auto_approved: item.approved?,
                        entry: CLIP_ENTRIES.include?(attrs[:entry]) ? attrs[:entry] : "popup",
                        has_quote: attrs[:quote].present?, has_note: attrs[:note].present?,
                        has_image: item.image_source_url.present? }
        )
        render json: { data: clip_json(item) }, status: :created
      rescue ::Feed::Items::Duplicate => e
        render_error(e.message, code: "duplicate", status: :conflict,
                                details: { existing_id: e.item.id, existing_status: e.item.status,
                                           app_url: item_url(e.item) })
      rescue ::Feed::Items::Invalid => e
        render_error(e.message, code: "invalid", status: :unprocessable_content)
      end

      # GET /v1/extension/reddit_posts?url=
      # The workspaces a Reddit post can be added to, and where it already is.
      # The member picks one in the popup, so these two actions reach every
      # workspace they are an active member of, not only the token's own.
      def reddit_options
        @extension_token.touch_last_used!
        workspaces = member_workspaces.order(:name).map do |workspace|
          { id: workspace.id, name: workspace.name, current: workspace.id == current_workspace.id,
            **PostImports::RedditPost.new(workspace: workspace, user: current_user).options(params[:url]) }
        end
        render json: { data: { workspaces: workspaces } }
      end

      # POST /v1/extension/reddit_posts
      #   { url, workspace_id, author_type, title, body, published_at, image_url, amplify, metrics: {} }
      # Adds a Reddit post, or updates the numbers of one already added.
      def reddit_posts
        attrs = reddit_params
        workspace = member_workspaces.find_by(id: attrs[:workspace_id])
        return render_error("Choose one of your workspaces.", code: "unknown_workspace", status: :not_found) unless workspace

        result = PostImports::RedditPost.new(workspace: workspace, user: current_user).call(
          **attrs.to_h.symbolize_keys.except(:workspace_id, :amplify),
          author_type: attrs[:author_type], url: attrs[:url],
          amplify: ActiveModel::Type::Boolean.new.cast(attrs[:amplify]) == true
        )
        @extension_token.touch_last_used!
        capture_reddit_post(workspace, result)
        render json: { data: reddit_json(workspace, result) }, status: result.created ? :created : :ok
      rescue PostImports::RedditPost::Forbidden => e
        render_error(e.message, code: "forbidden", status: :forbidden)
      rescue PostImports::RedditPost::Invalid => e
        render_error(e.message, code: "invalid", status: :unprocessable_content)
      end

      # GET /api/v1/extension/status
      # Returns connection status for the extension popup, and whether the
      # person can clip and where a clip lands (spec 14.2).
      def status
        @extension_token.touch_last_used!
        render json: {
          data: {
            connected: true,
            user: {
              id: @extension_token.user.id,
              name: @extension_token.user.display_name,
              email: @extension_token.user.email
            },
            workspace: {
              id: @extension_token.workspace.id,
              name: @extension_token.workspace.name
            },
            last_sync: @extension_token.last_used_at,
            expires_at: @extension_token.expires_at,
            app_url: app_url,
            feed: {
              enabled: feed_enabled?,
              can_clip: feed_policy.create?,
              clips_approved_at_once: feed_policy.approve?
            }
          }
        }
      end

      private

      def current_user = @extension_token.user
      def current_workspace = @extension_token.workspace
      def feed = ::Feed::Items.new(workspace: current_workspace, user: current_user)
      def feed_policy = @feed_policy ||= FeedItemPolicy.new(current_user, FeedItem.new(workspace: current_workspace))
      def feed_enabled? = FeatureFlagService.flags_for(workspace: current_workspace, user: current_user)["feed"] == true
      def app_url = ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com").chomp("/")

      # The Feed card in the app: the Feed tab once approved, the waiting list before.
      def item_url(item)
        tab = item.approved? ? "" : "tab=approvals&"
        "#{app_url}/feed?#{tab}item=#{item.id}"
      end

      # The same refusals as the app's own Feed (require_module!, FeedItemPolicy).
      def require_feed!
        unless feed_enabled?
          return render json: { error: { code: "module_disabled", message: "The Feed is not turned on for this workspace." } },
                        status: :not_found
        end
        return if feed_policy.create?

        render_error("Only workspace members can clip to the Feed.", code: "forbidden", status: :forbidden)
      end

      def member_workspaces
        Workspace.where(id: current_user.workspace_memberships.where(status: :active).select(:workspace_id))
      end

      def reddit_params
        params.permit(:url, :workspace_id, :author_type, :title, :body, :published_at, :image_url, :amplify,
                      metrics: [:views, :upvotes, :upvote_ratio, :comments, :shares, :reposts, :awards,
                                { top_countries: %i[name percent] }])
      end

      def reddit_json(workspace, result)
        { id: result.event.id, created: result.created, app_url: "#{app_url}/analytics?workspace=#{workspace.id}",
          feed_status: result.feed_item&.status, amplified: result.amplification_post.present? }
      end

      def capture_reddit_post(workspace, result)
        PosthogService.capture(
          distinct_id: current_user.id, event: "reddit_post_added",
          properties: { workspace_id: workspace.id, updated: !result.created, author_type: result.event.author_type,
                        has_views: result.event.post_metrics.key?("views"), amplified: result.amplification_post.present? }
        )
      end

      def clip_params
        params.permit(:url, :quote, :note, :image_url, :entry,
                      page_metadata: %i[title description site_name image_url canonical_url])
      end

      # merged: the link was already waiting, and this clip was added to it (6.4).
      def clip_json(item)
        {
          id: item.id, status: item.status, title: item.title, site_name: item.site_name, url: item.url,
          merged: !item.previously_new_record?, app_url: item_url(item)
        }
      end

      def store(snapshot)
        snapshot = ActionController::Parameters.new unless snapshot.is_a?(ActionController::Parameters)
        data = snapshot[:data]

        @extension_token.extension_analytics_snapshots.create!(
          user: @extension_token.user,
          workspace: @extension_token.workspace,
          snapshot_type: snapshot[:type],
          # Free-form per snapshot type; stored as JSON, never mass-assigned.
          data: data.respond_to?(:to_unsafe_h) ? data.to_unsafe_h : {},
          collected_at: snapshot[:collected_at] || Time.current,
          linkedin_page_url: snapshot[:page_url],
          extension_version: snapshot[:extension_version] || @extension_token.metadata["extension_version"]
        )
      end

      # A token stops working when its owner is disabled or leaves the workspace.
      def token_owner_active?(token)
        token.user.disabled_at.blank? &&
          token.user.workspace_memberships.exists?(workspace_id: token.workspace_id, status: :active)
      end

      def authenticate_extension_token!
        token_value = request.headers["X-Olli-Extension-Token"] ||
                      params[:extension_token]

        unless token_value.present?
          return render json: { error: { code: "UNAUTHORIZED", message: "Extension token required" } }, status: :unauthorized
        end

        @extension_token = ExtensionToken.authenticate(token_value)

        return if @extension_token && token_owner_active?(@extension_token)

        render json: { error: { code: "UNAUTHORIZED", message: "Invalid or expired extension token" } }, status: :unauthorized
      end
    end
  end
end
