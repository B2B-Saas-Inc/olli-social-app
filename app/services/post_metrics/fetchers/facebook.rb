# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Reactions need pages_read_engagement, which every Facebook connection has.
    # The comment count is user content on the Page, which Meta can also tie to
    # pages_read_user_content. Views need read_insights. Meta retired
    # post_impressions; post_media_view is its replacement.
    #
    # Graph API v26.0 and later refuse the ids= parameter, so each post is read
    # on its own with GET /{post-id}?fields=...
    class Facebook < Base
      INSIGHTS_SCOPE = "read_insights"
      REACTIONS = "reactions.summary(total_count).limit(0)"
      COMMENTS = "comments.summary(total_count).limit(0)"
      SHARES = "shares"
      VIEWS = "insights.metric(post_media_view)"
      COUNTS = [REACTIONS, COMMENTS].join(",")
      # What each field is called on the analytics page.
      NAMES = { REACTIONS => "likes", COMMENTS => "comments", SHARES => "shares", VIEWS => "views" }.freeze

      def fetch(events)
        @refused = {}
        @error = nil
        found = {}
        # Each Page answers with its own token.
        events.group_by(&:social_account).each do |account, page_events|
          # A video is not a post: it has no shares field. A field Facebook
          # refuses once is not asked for again for the rest of the Page.
          fields = { post: post_fields, video: [REACTIONS, COMMENTS] }
          page_events.each do |event|
            kind = event.external_post_url.to_s.include?("/videos/") ? :video : :post
            values = read(event.external_post_id, fields[kind], account.publishing_token)
            found[event] = values if values.present?
          end
        end
        # Not one post could be read: the read failed, and says why.
        raise @error if found.empty? && @error

        found
      end

      def warning
        return if @refused.blank?

        "Facebook would not give Olli the #{@refused.keys.to_sentence} count#{"s" if @refused.size > 1}: " \
          "#{@refused.values.first} Reconnect Facebook and allow the permissions it asks for."
      end

      private

      def insights?
        integration.scopes.to_a.include?(INSIGHTS_SCOPE)
      end

      def post_fields
        fields = [REACTIONS, COMMENTS, SHARES]
        insights? ? fields + [VIEWS] : fields
      end

      # Facebook turns the whole request down when it refuses one field, so each
      # field is then asked for alone and the ones it answers are kept. When it
      # answers none, the post itself could not be read (deleted, say) and is
      # skipped. An expired token is not retried.
      def read(id, fields, token)
        values(get(id, fields, token), fields)
      rescue Faraday::UnauthorizedError
        raise
      rescue Faraday::ClientError => e
        fields.one? ? skip(e) : read_each(id, fields, token, e)
      end

      def read_each(id, fields, token, error)
        given = {}
        refused = {}
        fields.each do |field|
          given.merge!(values(get(id, [field], token), [field]))
        rescue Faraday::UnauthorizedError
          raise
        rescue Faraday::ClientError => e
          refused[field] = e
        end
        return skip(error) if given.empty?

        refused.each do |field, e|
          @refused[NAMES.fetch(field)] ||= Social::ErrorMessage.from(e)
          fields.delete(field)
        end
        given
      end

      def skip(error)
        @error = error
        nil
      end

      def get(id, fields, token)
        Social::Http.get("#{::Meta::OAuthService.graph_url}/#{ERB::Util.url_encode(id)}",
                         fields: fields.join(","), access_token: token)
      end

      def values(post, asked)
        found = {}
        found["likes"] = post.dig("reactions", "summary", "total_count") if asked.include?(REACTIONS)
        found["comments"] = post.dig("comments", "summary", "total_count") if asked.include?(COMMENTS)
        # A post nobody shared has no shares field at all.
        found["shares"] = post.dig("shares", "count") || 0 if asked.include?(SHARES)
        found["views"] = insight_values(post.dig("insights", "data"))["post_media_view"] if asked.include?(VIEWS)
        found
      end
    end
  end
end
