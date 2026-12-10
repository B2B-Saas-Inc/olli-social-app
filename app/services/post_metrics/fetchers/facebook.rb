# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Reactions need pages_read_engagement, which every Facebook connection has.
    # The comment count is user content on the Page, which Meta can also tie to
    # pages_read_user_content. Views need read_insights. Meta retired
    # post_impressions; post_media_view is its replacement.
    class Facebook < Base
      INSIGHTS_SCOPE = "read_insights"
      BATCH = 50
      REACTIONS = "reactions.summary(total_count).limit(0)"
      COMMENTS = "comments.summary(total_count).limit(0)"
      SHARES = "shares"
      VIEWS = "insights.metric(post_media_view)"
      COUNTS = [REACTIONS, COMMENTS].join(",")
      # What each field is called on the analytics page.
      NAMES = { REACTIONS => "likes", COMMENTS => "comments", SHARES => "shares", VIEWS => "views" }.freeze

      def fetch(events)
        @refused = {}
        found = {}
        # Each Page answers with its own token.
        events.group_by(&:social_account).each do |account, page_events|
          videos, posts = page_events.partition { |event| event.external_post_url.to_s.include?("/videos/") }
          read(posts, post_fields, account.publishing_token, found)
          # A video is not a post: it has no shares field.
          read(videos, [REACTIONS, COMMENTS], account.publishing_token, found)
        end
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

      def read(events, fields, token, found)
        events.each_slice(BATCH) do |slice|
          by_id = slice.index_by(&:external_post_id)
          answers(by_id.keys, fields, token).each do |asked, body|
            body.each do |id, post|
              event = by_id[id]
              next unless event && post.is_a?(Hash)

              (found[event] ||= {}).merge!(values(post, asked))
            end
          end
        end
      end

      # Facebook turns the whole request down when it refuses one field, so each
      # field is then asked for alone and the ones it answers are kept. Only when
      # it refuses every one is the read a failure. An expired token is not
      # retried. Returns [[fields asked, response]].
      def answers(ids, fields, token)
        [[fields, get(ids, fields, token)]]
      rescue Faraday::ClientError => e
        raise if fields.one? || e.is_a?(Faraday::UnauthorizedError)

        answered = fields.filter_map { |field| answer(ids, field, token) }
        raise e if answered.empty?

        answered
      end

      def answer(ids, field, token)
        [[field], get(ids, [field], token)]
      rescue Faraday::ClientError => e
        raise if e.is_a?(Faraday::UnauthorizedError)

        @refused[NAMES.fetch(field)] ||= Social::ErrorMessage.from(e)
        nil
      end

      def get(ids, fields, token)
        Social::Http.get("#{::Meta::OAuthService.graph_url}/", ids: ids.join(","), fields: fields.join(","), access_token: token)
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
