# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Reactions need pages_read_engagement, which every Facebook connection has.
    # The comment count is user content on the Page, which Meta can also tie to
    # pages_read_user_content. Views need read_insights. Meta retired
    # post_impressions; post_media_view is its replacement.
    #
    # What can be asked depends on what the stored id names:
    #   a Page post ({page-id}_{post-id})  reactions, comments, shares, insights
    #   a video or reel Olli published     likes, comments, and /video_insights
    #   any other bare id (a photo)        likes, and comments where it has them
    # Only a post has a reactions field: asking a video or a photo for it is
    # refused with "(#100) Tried accessing nonexisting field (reactions)".
    #
    # Graph API v26.0 and later refuse the ids= parameter, so each post is read
    # on its own with GET /{post-id}?fields=...
    class Facebook < Base
      INSIGHTS_SCOPE = "read_insights"
      REACTIONS = "reactions.summary(total_count).limit(0)"
      LIKES = "likes.summary(total_count).limit(0)"
      COMMENTS = "comments.summary(total_count).limit(0)"
      SHARES = "shares"
      VIEWS = "insights.metric(post_media_view)"
      # What each field is called on the analytics page.
      NAMES = { REACTIONS => "likes", LIKES => "likes", COMMENTS => "comments", SHARES => "shares", VIEWS => "views" }.freeze
      VIDEO_URL = %r{/(videos|reel)/}
      # Plays of a reel, then of any other video, best first.
      VIDEO_VIEWS = %w[fb_reels_total_plays blue_reels_play_count total_video_views].freeze
      # Counts by action, where a video's shares are found.
      VIDEO_ACTIONS = %w[post_video_social_actions total_video_stories_by_action_type].freeze
      # Graph error codes for a permission the connection lacks: 10, 200 to 299.
      PERMISSION_CODES = [10, *200..299].freeze

      def fetch(events)
        @denied = {}
        @not_given = {}
        @error = nil
        found = {}
        # Each Page answers with its own token.
        events.group_by(&:social_account).each do |account, page_events|
          # Permissions are the Page's, so a field Facebook denies once is not
          # asked for again for the rest of the Page.
          @withheld = []
          page_events.each do |event|
            values = read_event(event, account.publishing_token)
            found[event] = values if values.present?
          end
        end
        # Not one post could be read: the read failed, and says why.
        raise @error if found.empty? && @error

        found
      end

      # Only a missing permission is put right by reconnecting.
      def warning
        [denied_warning, not_given_warning].compact.join(" ").presence
      end

      private

      def denied_warning
        return if @denied.blank?

        "Facebook would not give Olli the #{counts(@denied.keys)}: " \
          "#{@denied.values.first} Reconnect Facebook and allow the permissions it asks for."
      end

      def not_given_warning
        names = @not_given.to_h.keys - @denied.to_h.keys
        "Facebook did not give the #{counts(names)} for some posts." if names.any?
      end

      def counts(names)
        "#{names.to_sentence} count#{"s" if names.size > 1}"
      end

      def insights?
        integration.scopes.to_a.include?(INSIGHTS_SCOPE)
      end

      def read_event(event, token)
        id = event.external_post_id
        kind = kind_of(event)
        values = read(id, fields_for(kind) - @withheld, token)
        return values unless kind == :video && values.present? && insights?

        values.merge(video_insights(id, token))
      end

      # An imported video has a post's id and a video's link, so the id decides.
      def kind_of(event)
        return :post if event.external_post_id.to_s.include?("_")

        event.external_post_url.to_s.match?(VIDEO_URL) ? :video : :object
      end

      def fields_for(kind)
        return [LIKES, COMMENTS] unless kind == :post

        insights? ? [REACTIONS, COMMENTS, SHARES, VIEWS] : [REACTIONS, COMMENTS, SHARES]
      end

      # Facebook turns the whole request down when it refuses one field, so each
      # field is then asked for alone and the ones it answers are kept. When it
      # answers none, the post itself could not be read (deleted, say) and is
      # skipped. An expired token is not retried.
      def read(id, fields, token)
        return if fields.empty?

        values(get(id, { fields: fields.join(",") }, token), fields)
      rescue Faraday::UnauthorizedError
        raise
      rescue Faraday::ClientError => e
        fields.one? ? skip(e) : read_each(id, fields, token, e)
      end

      def read_each(id, fields, token, error)
        given = {}
        refused = {}
        fields.each do |field|
          given.merge!(values(get(id, { fields: field }, token), [field]))
        rescue Faraday::UnauthorizedError
          raise
        rescue Faraday::ClientError => e
          refused[field] = e
        end
        return skip(error) if given.empty?

        refused.each { |field, e| @withheld << field if note(id, NAMES.fetch(field), e) }
        given
      end

      # A video's own insights edge. Its likes and comments stand without it.
      def video_insights(id, token)
        return {} if @withheld.include?(:video_insights)

        given = insight_values(get("#{id}/video_insights", {}, token)["data"])
        { "views" => given.values_at(*VIDEO_VIEWS).compact.first, "shares" => video_shares(given) }.compact
      rescue Faraday::UnauthorizedError
        raise
      rescue Faraday::ClientError => e
        @withheld << :video_insights if note(id, "views", e)
        {}
      end

      def video_shares(given)
        given.values_at(*VIDEO_ACTIONS).grep(Hash).filter_map { |actions| actions.transform_keys(&:downcase)["share"] }.first
      end

      # Keeps why a count is missing. True when the connection lacks a permission.
      def note(id, name, error)
        denied = permission?(error)
        (denied ? @denied : @not_given)[name] ||= Social::ErrorMessage.from(error)
        Rails.logger.info("[PostMetrics] facebook post #{id}: no #{name} count: #{Social::ErrorMessage.from(error)}")
        denied
      end

      def permission?(error)
        body = JSON.parse(error.response_body.to_s)
        body.is_a?(Hash) && body["error"].is_a?(Hash) && PERMISSION_CODES.include?(body.dig("error", "code").to_i)
      rescue JSON::ParserError
        false
      end

      def skip(error)
        @error = error
        nil
      end

      def get(path, params, token)
        path = path.split("/").map { |part| ERB::Util.url_encode(part) }.join("/")
        Social::Http.get("#{::Meta::OAuthService.graph_url}/#{path}", params.merge(access_token: token))
      end

      # A count the answer leaves out stays out: it was not read, so it is not 0.
      def values(post, asked)
        found = {}
        found["likes"] = post.dig("reactions", "summary", "total_count") if asked.include?(REACTIONS)
        found["likes"] = post.dig("likes", "summary", "total_count") if asked.include?(LIKES)
        found["comments"] = post.dig("comments", "summary", "total_count") if asked.include?(COMMENTS)
        # A post nobody shared has no shares field at all.
        found["shares"] = post.dig("shares", "count") || 0 if asked.include?(SHARES)
        found["views"] = insight_values(post.dig("insights", "data"))["post_media_view"] if asked.include?(VIEWS)
        found.compact
      end
    end
  end
end
