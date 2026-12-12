# frozen_string_literal: true

module PostImports
  module Importers
    # Lists one connected account's recent posts, newest first. Subclasses
    # return Post values for posts made since the date given, at most MAX_POSTS
    # of them, reading at most MAX_PAGES pages.
    class Base
      MAX_POSTS = 200
      MAX_PAGES = 10

      # other_ids: ids the network also knows this post by (a Facebook video's
      # own id, say), so that a post Olli published under one is recognised.
      Post = Data.define(:id, :url, :text, :title, :published_at, :other_ids) do
        def initialize(id:, url:, text:, published_at:, title: nil, other_ids: [])
          super
        end

        def ids
          [id, *other_ids].compact_blank.uniq
        end
      end

      attr_reader :account, :integration

      def initialize(account)
        @account = account
        @integration = account.integration
      end

      # Whether this account can be read at all. When false, #unavailable_reason says why.
      def available?
        true
      end

      def unavailable_reason
        nil
      end

      def posts(since:)
        raise NotImplementedError
      end

      private

      # Reads pages until MAX_POSTS posts are found, a page ends before
      # `since`, or there is no next page. The block takes a page cursor (nil
      # for the first) and returns [items, next cursor].
      def collect(since)
        found = []
        cursor = nil
        MAX_PAGES.times do
          items, cursor = yield(cursor)
          items = Array(items)
          posts = items.filter_map { |item| build(item) }
          found.concat(posts.select { |post| post.published_at >= since })
          oldest = posts.map(&:published_at).min
          break if found.size >= MAX_POSTS || cursor.blank? || items.empty? || (oldest && oldest < since)
        end
        found.uniq(&:id).first(MAX_POSTS)
      end

      def build(_item)
        raise NotImplementedError
      end

      def time(value)
        Time.zone.parse(value.to_s)
      rescue ArgumentError
        nil
      end

      # Graph API pages: the items and the cursor of the next page, if any.
      def graph_page(response)
        next_cursor = response.dig("paging", "cursors", "after") if response.dig("paging", "next").present?
        [response["data"], next_cursor]
      end
    end
  end
end
