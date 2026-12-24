# frozen_string_literal: true

require "ruby_pi"

module Ai
  # Avatar tools for the features added on 2026-12-08: post numbers on every
  # network, @mention tags, short links and their clicks, and Studio. Each tool
  # checks the plan and module gates its REST endpoint checks. Included in
  # AvatarToolRegistry, which provides @workspace and @user.
  module AvatarFeatureTools
    include AvatarStudioTools

    # ruby-pi's object builder takes properties only, so this one is written out.
    UTM_SCHEMA = {
      type: "object",
      description: "UTM parameters to change, by name (utm_source, utm_medium, utm_campaign, ...). Each is " \
                   "{ value, override }; value may use fields such as {network} or {campaign}.",
      additionalProperties: {
        type: "object",
        properties: { value: { type: "string" }, override: { type: "boolean" } }
      }
    }.freeze

    private

    def feature_tools
      post_metric_tools + mention_tools + link_tools + studio_tools + feed_tools + posting_tools + automation_tools + goal_tools +
        comment_campaign_tools
    end

    # The Feed (spec 13.3): same service and policy as /feed_items.
    def feed_tools = FeedToolDefinitions.call(workspace: @workspace, user: @user)

    def posting_tools = PostingToolDefinitions.call(workspace: @workspace, user: @user)

    # Goals, streak and next actions (spec 9, 13.3): the caller's own only.
    def goal_tools = GoalToolDefinitions.call(workspace: @workspace, user: @user)

    # Automations (spec 13.3). Turning one on waits for the user's confirmation.
    def automation_tools = AutomationToolDefinitions.call(**in_chat)

    # Comment to DM. Turning one on waits for the user's confirmation.
    def comment_campaign_tools = CommentCampaignToolDefinitions.call(**in_chat)

    def in_chat = { workspace: @workspace, user: @user, conversation: @conversation, turn: @turn }

    def post_metric_tools
      metrics = PostMetricsTools.new(workspace: @workspace, user: @user)
      [
        ::RubyPi::Tool.define(
          name: "get_post_metrics",
          description: PostMetricsTools::POST_METRICS_DESCRIPTION,
          category: :analytics,
          parameters: ::RubyPi::Schema.object(
            period: ::RubyPi::Schema.string("Time period (default: last_30_days)", enum: PostMetricsTools::PERIODS),
            platform: ::RubyPi::Schema.string("Only this network", enum: PostMetricsTools::NETWORKS),
            limit: ::RubyPi::Schema.integer("Max posts to list, newest first (default: 20, max: 100)")
          )
        ) { |args| metrics.post_metrics(args) },

        ::RubyPi::Tool.define(
          name: "sync_x_post_metrics",
          description: PostMetricsTools::SYNC_X_DESCRIPTION,
          category: :analytics,
          parameters: ::RubyPi::Schema.object
        ) { |args| metrics.sync_x(args) }
      ]
    end

    def mention_tools
      mentions = MentionTools.new(workspace: @workspace, user: @user)
      [
        ::RubyPi::Tool.define(
          name: "search_mentions",
          description: MentionTools::SEARCH_DESCRIPTION,
          category: :mentions,
          parameters: ::RubyPi::Schema.object(
            query: ::RubyPi::Schema.string("Name or handle to look for. Empty lists people tagged recently."),
            include_bluesky: ::RubyPi::Schema.boolean("Also search Bluesky (queries of 2+ characters)")
          )
        ) { |args| mentions.search(args) },

        ::RubyPi::Tool.define(
          name: "create_mention",
          description: MentionTools::CREATE_DESCRIPTION,
          category: :mentions,
          parameters: ::RubyPi::Schema.object(
            key: ::RubyPi::Schema.string("A suggestion's key from search_mentions, or \"linkedin\"", required: true),
            profile: ::RubyPi::Schema.string("With key \"linkedin\": a LinkedIn URL or URN"),
            name: ::RubyPi::Schema.string("With key \"linkedin\": the name as it appears on LinkedIn")
          )
        ) { |args| mentions.create(args) }
      ]
    end

    def link_tools
      links = LinkTools.new(workspace: @workspace, user: @user)
      [
        ::RubyPi::Tool.define(
          name: "get_link_settings",
          description: LinkTools::SETTINGS_DESCRIPTION,
          category: :links,
          parameters: ::RubyPi::Schema.object
        ) { |args| links.settings(args) },

        ::RubyPi::Tool.define(
          name: "update_link_settings",
          description: LinkTools::UPDATE_DESCRIPTION,
          category: :links,
          parameters: ::RubyPi::Schema.object(
            shorten_by_default: ::RubyPi::Schema.boolean("Whether new posts shorten their links"),
            domain_id: ::RubyPi::Schema.string("Active own domain ID, or an empty string for Olli's domain"),
            utm: UTM_SCHEMA
          )
        ) { |args| links.update(args) },

        ::RubyPi::Tool.define(
          name: "get_short_link_clicks",
          description: LinkTools::CLICKS_DESCRIPTION,
          category: :links,
          parameters: ::RubyPi::Schema.object(
            since: ::RubyPi::Schema.string("Count clicks from this date (YYYY-MM-DD)", format: "date"),
            calendar_event_id: ::RubyPi::Schema.string("Only the links in this post"),
            network: ::RubyPi::Schema.string("Only links posted to this network", enum: SocialAccount::PLATFORMS),
            limit: ::RubyPi::Schema.integer("Max links to list, newest first (default: 20, max: 200)")
          )
        ) { |args| links.clicks(args) }
      ]
    end
  end
end
