# frozen_string_literal: true

module Ai
  # The avatar's Feed tools as RubyPi definitions (spec 13.3). Each one calls
  # Ai::FeedTools, which applies the endpoints' flag, policy and service.
  module FeedToolDefinitions
    module_function

    def call(workspace:, user:)
      feed = FeedTools.new(workspace: workspace, user: user)
      id = -> { ::RubyPi::Schema.string("UUID of the Feed item", required: true) }
      url = -> { ::RubyPi::Schema.string("The web address, http or https", required: true) }
      limit = ::RubyPi::Schema.integer("Max items, newest first (default: 20, max: 100)")
      [
        ::RubyPi::Tool.define(
          name: "get_feed_items", description: FeedTools::LIST_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(
            source: ::RubyPi::Schema.string("Only this source", enum: FeedItem::SOURCE_FILTERS.keys), limit: limit
          )
        ) { |args| feed.list(args) },
        ::RubyPi::Tool.define(
          name: "get_feed_approvals", description: FeedTools::APPROVALS_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(limit: limit)
        ) { |args| feed.approvals(args) },
        ::RubyPi::Tool.define(
          name: "preview_link", description: FeedTools::PREVIEW_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(url: url.call)
        ) { |args| feed.preview(args) },
        ::RubyPi::Tool.define(
          name: "clip_to_feed", description: FeedTools::CLIP_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(
            url: url.call,
            quote: ::RubyPi::Schema.string("A line from the page, up to 500 characters"),
            note: ::RubyPi::Schema.string("A note for the team, up to 140 characters")
          )
        ) { |args| feed.clip(args) },
        ::RubyPi::Tool.define(
          name: "get_feed_item", description: FeedTools::GET_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(feed_item_id: id.call)
        ) { |args| feed.show(args) },
        ::RubyPi::Tool.define(
          name: "approve_feed_item", description: FeedTools::APPROVE_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(feed_item_id: id.call)
        ) { |args| feed.approve(args) },
        ::RubyPi::Tool.define(
          name: "dismiss_feed_item", description: FeedTools::DISMISS_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(feed_item_id: id.call)
        ) { |args| feed.dismiss(args) },
        ::RubyPi::Tool.define(
          name: "restore_feed_item", description: FeedTools::RESTORE_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(feed_item_id: id.call)
        ) { |args| feed.restore(args) },
        ::RubyPi::Tool.define(
          name: "pin_feed_item", description: FeedTools::PIN_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(
            feed_item_id: id.call, pinned: ::RubyPi::Schema.boolean("false to unpin (default: true)")
          )
        ) { |args| feed.pin(args) },
        ::RubyPi::Tool.define(
          name: "get_feed_settings", description: FeedTools::SETTINGS_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object
        ) { |args| feed.settings(args) },
        ::RubyPi::Tool.define(
          name: "update_feed_settings", description: FeedTools::UPDATE_SETTINGS_DESCRIPTION, category: :feed,
          parameters: ::RubyPi::Schema.object(
            approve_company_posts: ::RubyPi::Schema.boolean("Company page posts join the Feed at once"),
            hold_member_posts: ::RubyPi::Schema.boolean("Members' own posts wait for an admin"),
            hold_rss_items: ::RubyPi::Schema.boolean("RSS items wait for an admin")
          )
        ) { |args| feed.update_settings(args) }
      ]
    end
  end
end
