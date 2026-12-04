# frozen_string_literal: true

require "ruby_pi"

# AvatarToolRegistry — Registers all 34 avatar AI tools using the ruby-pi DSL.
#
# Tools are organized by domain category and can be subsetted by intent.
# All tool implementations delegate to ActiveRecord models directly (in-process),
# returning JSON-serializable hashes (never raw ActiveRecord objects).
#
# Categories:
#   :campaigns  — list, create, update, archive campaigns
#   :drafts     — list, get, create, update, delete, publish drafts/posts
#   :calendar   — list, create, update, delete scheduled calendar events
#   :analytics  — engagement metrics, visitor sessions, leaderboard
#   :content    — AI content generation, writing samples, compose prompts
#   :icps       — manage Ideal Customer Profiles
#   :linkedin   — LinkedIn-specific actions (direct post, reply, amplification)
#   :workspace  — industries, products, team members, assets, notifications, integrations, onboarding
#
# Usage:
#   registry = AvatarToolRegistry.registry_for(user: user, workspace: workspace)
#   # => ::RubyPi::Tools::Registry pre-loaded with all 34 tools scoped to user/workspace
#
#   # Filter by category:
#   registry.by_category(:campaigns)  # => [Definition, ...]
#
#   # Subset by name:
#   registry.subset([:get_campaigns, :create_campaign])  # => new Registry

module Ai
  class AvatarToolRegistry
    # Schema version — bump when tool definitions change.
    # The MCP server uses this to detect schema staleness.
    SCHEMA_VERSION = "1.0.0"

    # Returns tool schemas in OpenAI function format for MCP consumption.
    # Does not require user/workspace context — schema only, no implementations.
    # The MCP server calls this via the /api/v1/ai/avatar_schemas endpoint
    # at startup to sync its tool definitions with the Rails source of truth.
    #
    # @return [Array<Hash>] Tool schemas in OpenAI function-calling format.
    def self.schema_definitions
      # Build tools with nil user/workspace — implementations won't be called,
      # we only need the name, description, and parameter schemas.
      new(user: nil, workspace: nil).all_tools.map(&:to_openai_format)
    end

    # Builds and returns a ::RubyPi::Tools::Registry containing all 34 avatar tools,
    # each bound to the given user and workspace context.
    #
    # @param user [User] The current authenticated user.
    # @param workspace [Workspace] The user's active workspace.
    # @return [::RubyPi::Tools::Registry] A fully-loaded registry instance.
    def self.registry_for(user:, workspace:)
      registry = ::RubyPi::Tools::Registry.new
      new(user: user, workspace: workspace).all_tools.each { |tool| registry.register(tool) }
      registry
    end

    # @param user [User] The current authenticated user.
    # @param workspace [Workspace] The user's active workspace.
    def initialize(user:, workspace:)
      @user = user
      @workspace = workspace
    end

    # Returns all 34 tool definitions as a flat array.
    #
    # @return [Array<::RubyPi::Tools::Definition>] All tool definitions.
    def all_tools
      campaign_tools +
        draft_tools +
        calendar_tools +
        analytics_tools +
        content_tools +
        icp_tools +
        linkedin_tools +
        workspace_tools
    end

    private

    # ============================================================================
    # CAMPAIGNS — 4 tools
    # List, create, update, and archive campaigns within the workspace.
    # ============================================================================

    def campaign_tools
      [
        # ── get_campaigns ──
        # Lists campaigns with optional filtering by status, team, and result limit.
        ::RubyPi::Tool.define(
          name: "get_campaigns",
          description: "List campaigns in the workspace. Can filter by status, team, or limit results.",
          category: :campaigns,
          parameters: ::RubyPi::Schema.object(
            status: ::RubyPi::Schema.string(
              "Filter by campaign status",
              enum: %w[draft active completed archived]
            ),
            team_id: ::RubyPi::Schema.integer("Filter by team ID"),
            limit: ::RubyPi::Schema.integer("Max number of campaigns to return (default: 20)")
          )
        ) do |args|
          campaigns = @workspace.campaigns.includes(:creator, :teams, :icps, :industries)
          campaigns = campaigns.by_status(args[:status]) if args[:status].present?
          campaigns = campaigns.for_team(args[:team_id]) if args[:team_id].present?
          campaigns = campaigns.limit(args[:limit] || 20)

          {
            campaigns: campaigns.map do |c|
              {
                id: c.id,
                title: c.title,
                description: c.description,
                status: c.status,
                purpose: c.purpose,
                start_date: c.start_date,
                end_date: c.end_date,
                teams: c.teams.pluck(:name),
                created_by: c.creator&.display_name || c.creator&.email,
                icps: c.icps.pluck(:name),
                industries: c.industries.pluck(:name),
                assigned_users_count: c.assigned_users.count,
                drafts_count: c.drafts.count,
                events_count: c.calendar_events.count
              }
            end,
            total: campaigns.count
          }
        end,

        # ── create_campaign ──
        # Creates a new campaign with title (required) and optional metadata.
        # Optionally assigns the campaign to a team.
        ::RubyPi::Tool.define(
          name: "create_campaign",
          description: "Create a new campaign in the workspace.",
          category: :campaigns,
          parameters: ::RubyPi::Schema.object(
            title: ::RubyPi::Schema.string("Campaign title", required: true),
            description: ::RubyPi::Schema.string("Campaign description"),
            purpose: ::RubyPi::Schema.string(
              "Campaign purpose",
              enum: %w[awareness conversion engagement other]
            ),
            status: ::RubyPi::Schema.string(
              "Initial status (default: draft)",
              enum: %w[draft active]
            ),
            start_date: ::RubyPi::Schema.string("Campaign start date (YYYY-MM-DD)", format: "date"),
            end_date: ::RubyPi::Schema.string("Campaign end date (YYYY-MM-DD)", format: "date"),
            team_id: ::RubyPi::Schema.integer("Assign to team by ID")
          )
        ) do |args|
          campaign = @workspace.campaigns.new(
            title: args[:title],
            description: args[:description],
            purpose: args[:purpose] || "awareness",
            status: args[:status] || "draft",
            start_date: args[:start_date],
            end_date: args[:end_date],
            created_by_id: @user.id
          )

          if campaign.save
            CampaignTeam.create(campaign: campaign, team_id: args[:team_id]) if args[:team_id].present?
            { success: true, campaign: { id: campaign.id, title: campaign.title, status: campaign.status } }
          else
            { success: false, errors: campaign.errors.full_messages }
          end
        end,

        # ── update_campaign ──
        # Updates an existing campaign. Can change title, description, purpose, status, or dates.
        ::RubyPi::Tool.define(
          name: "update_campaign",
          description: "Update an existing campaign. Can change title, description, purpose, status, or dates.",
          category: :campaigns,
          parameters: ::RubyPi::Schema.object(
            id: ::RubyPi::Schema.string("Campaign ID", required: true),
            title: ::RubyPi::Schema.string("New campaign title"),
            description: ::RubyPi::Schema.string("New campaign description"),
            purpose: ::RubyPi::Schema.string(
              "Campaign purpose",
              enum: %w[awareness conversion engagement nurture]
            ),
            status: ::RubyPi::Schema.string(
              "Campaign status",
              enum: %w[draft active completed archived]
            ),
            start_date: ::RubyPi::Schema.string("Campaign start date (YYYY-MM-DD)", format: "date"),
            end_date: ::RubyPi::Schema.string("Campaign end date (YYYY-MM-DD)", format: "date")
          )
        ) do |args|
          campaign = @workspace.campaigns.find(args[:id])

          attrs = {}
          attrs[:title] = args[:title] if args[:title].present?
          attrs[:description] = args[:description] if args.key?(:description)
          attrs[:purpose] = args[:purpose] if args[:purpose].present?
          attrs[:status] = args[:status] if args[:status].present?
          attrs[:start_date] = args[:start_date] if args.key?(:start_date)
          attrs[:end_date] = args[:end_date] if args.key?(:end_date)

          if campaign.update(attrs)
            { success: true, campaign: { id: campaign.id, title: campaign.title, status: campaign.status } }
          else
            { success: false, errors: campaign.errors.full_messages }
          end
        end,

        # ── delete_campaign ──
        # Archives (soft-deletes) a campaign by setting its status to :archived.
        ::RubyPi::Tool.define(
          name: "delete_campaign",
          description: "Archive (soft-delete) a campaign by ID.",
          category: :campaigns,
          parameters: ::RubyPi::Schema.object(
            id: ::RubyPi::Schema.string("Campaign ID to archive", required: true)
          )
        ) do |args|
          campaign = @workspace.campaigns.find(args[:id])
          campaign.update!(status: :archived)
          { success: true, message: "Campaign '#{campaign.title}' archived." }
        end
      ]
    end

    # ============================================================================
    # DRAFTS — 6 tools
    # List, get, create, update, delete, and publish content drafts.
    # ============================================================================

    def draft_tools
      [
        # ── get_drafts ──
        # Lists content drafts with optional filtering by campaign, author, and limit.
        ::RubyPi::Tool.define(
          name: "get_drafts",
          description: "List content drafts in the workspace.",
          category: :drafts,
          parameters: ::RubyPi::Schema.object(
            campaign_id: ::RubyPi::Schema.integer("Filter by campaign ID"),
            user_id: ::RubyPi::Schema.integer("Filter by author user ID"),
            limit: ::RubyPi::Schema.integer("Max results (default: 20)")
          )
        ) do |args|
          drafts = @workspace.drafts
          drafts = drafts.where(campaign_id: args[:campaign_id]) if args[:campaign_id].present?
          drafts = drafts.where(user_id: args[:user_id]) if args[:user_id].present?
          drafts = drafts.limit(args[:limit] || 20).order(updated_at: :desc)

          {
            drafts: drafts.map do |d|
              {
                id: d.id,
                content: d.content&.truncate(200),
                platform: d.platform,
                user: d.user&.display_name || d.user&.email,
                campaign_id: d.campaign_id,
                scheduled_for: d.scheduled_for,
                updated_at: d.updated_at
              }
            end,
            total: drafts.count
          }
        end,

        # ── get_draft ──
        # Retrieves full details of a single draft including complete content.
        # Use get_drafts (list) first to find the draft ID.
        ::RubyPi::Tool.define(
          name: "get_draft",
          description: "Get full details of a single draft including complete content. " \
                       "Use this when you need to read, review, or reference a specific draft's full text. " \
                       "Use get_drafts (list) first to find the draft ID.",
          category: :drafts,
          parameters: ::RubyPi::Schema.object(
            draft_id: ::RubyPi::Schema.string("The UUID of the draft to retrieve", required: true)
          )
        ) do |args|
          draft = @workspace.drafts.find(args[:draft_id])

          {
            draft: {
              id: draft.id,
              content: draft.content,
              platform: draft.platform,
              status: draft.status,
              user: draft.user&.display_name || draft.user&.email,
              campaign_id: draft.campaign_id,
              scheduled_for: draft.scheduled_for,
              created_at: draft.created_at,
              updated_at: draft.updated_at
            }
          }
        end,

        # ── create_draft ──
        # Creates a new content draft with content (required) and optional metadata.
        ::RubyPi::Tool.define(
          name: "create_draft",
          description: "Create a new content draft.",
          category: :drafts,
          parameters: ::RubyPi::Schema.object(
            content: ::RubyPi::Schema.string("Draft body content", required: true),
            platform: ::RubyPi::Schema.string(
              "Target platform (default: linkedin)",
              enum: %w[linkedin twitter facebook instagram]
            ),
            campaign_id: ::RubyPi::Schema.string("Associate with a campaign"),
            scheduled_for: ::RubyPi::Schema.string("When to publish (ISO 8601)", format: "date-time")
          )
        ) do |args|
          draft = @workspace.drafts.new(
            content: args[:content],
            platform: args[:platform] || "linkedin",
            campaign_id: args[:campaign_id],
            scheduled_for: args[:scheduled_for],
            user: @user
          )

          if draft.save
            { success: true, draft: { id: draft.id, platform: draft.platform } }
          else
            { success: false, errors: draft.errors.full_messages }
          end
        end,

        # ── update_draft ──
        # Updates an existing draft's content, platform, campaign, or schedule.
        ::RubyPi::Tool.define(
          name: "update_draft",
          description: "Update an existing content draft. Can change content, platform, campaign association, or scheduled time.",
          category: :drafts,
          parameters: ::RubyPi::Schema.object(
            draft_id: ::RubyPi::Schema.string("The UUID of the draft to update", required: true),
            content: ::RubyPi::Schema.string("New content for the draft"),
            platform: ::RubyPi::Schema.string(
              "Change target platform",
              enum: %w[linkedin twitter facebook instagram]
            ),
            campaign_id: ::RubyPi::Schema.string("Associate with a campaign UUID"),
            scheduled_for: ::RubyPi::Schema.string("Schedule for publishing (ISO 8601)", format: "date-time")
          )
        ) do |args|
          draft = @workspace.drafts.find(args[:draft_id])

          attrs = {}
          attrs[:content] = args[:content] if args.key?(:content)
          attrs[:platform] = args[:platform] if args[:platform].present?
          attrs[:campaign_id] = args[:campaign_id] if args.key?(:campaign_id)
          attrs[:scheduled_for] = args[:scheduled_for] if args.key?(:scheduled_for)

          if draft.update(attrs)
            {
              success: true,
              draft: {
                id: draft.id,
                content: draft.content&.truncate(200),
                platform: draft.platform,
                campaign_id: draft.campaign_id,
                scheduled_for: draft.scheduled_for,
                updated_at: draft.updated_at
              }
            }
          else
            { success: false, errors: draft.errors.full_messages }
          end
        end,

        # ── delete_draft ──
        # Permanently deletes a content draft. Use get_drafts first to find the draft ID.
        ::RubyPi::Tool.define(
          name: "delete_draft",
          description: "Delete a content draft permanently. Use get_drafts first to find the draft ID.",
          category: :drafts,
          parameters: ::RubyPi::Schema.object(
            draft_id: ::RubyPi::Schema.string("The UUID of the draft to delete", required: true)
          )
        ) do |args|
          draft = @workspace.drafts.find(args[:draft_id])
          title = draft.content&.truncate(50)
          draft.destroy!
          { success: true, message: "Draft deleted: '#{title}'" }
        end,

        # ── publish_draft ──
        # Publishes a draft immediately to the connected social platform (e.g., LinkedIn).
        # The draft must exist and the workspace must have the target platform connected.
        # Use get_drafts first to find the draft ID, and get_integrations to verify connection.
        ::RubyPi::Tool.define(
          name: "publish_draft",
          description: "Publish a draft immediately to the connected social platform (e.g., LinkedIn). " \
                       "The draft must exist and the workspace must have the target platform connected. " \
                       "Use get_drafts first to find the draft ID, and get_integrations to verify a " \
                       "connected account exists.",
          category: :drafts,
          parameters: ::RubyPi::Schema.object(
            draft_id: ::RubyPi::Schema.string("The UUID of the draft to publish", required: true),
            integration_id: ::RubyPi::Schema.string(
              "Specific integration UUID to publish through. If omitted, uses the workspace's " \
              "default active integration for the draft's platform."
            ),
            author_type: ::RubyPi::Schema.string(
              "Publish as personal profile (member) or company page (organization). Default: member.",
              enum: %w[member organization]
            )
          )
        ) do |args|
          draft = @workspace.drafts.find(args[:draft_id])

          integration = if args[:integration_id].present?
                          @workspace.integrations.find(args[:integration_id])
                        else
                          @workspace.integrations.where(platform: draft.platform, status: :active).first
                        end

          raise "No active #{draft.platform} integration found. Connect #{draft.platform} first." unless integration

          author_type = args[:author_type] || "member"
          draft.update!(integration_id: integration.id, status: :publishing)
          PublishLinkedinPostJob.perform_later(draft, author_type: author_type)

          {
            success: true,
            draft: {
              id: draft.id,
              content: draft.content&.truncate(100),
              platform: draft.platform,
              status: "publishing",
              integration: integration.account_name
            },
            message: "Draft is being published to #{draft.platform}. It may take a moment to appear."
          }
        end
      ]
    end

    # ============================================================================
    # CALENDAR — 4 tools
    # List, create, update, and delete scheduled calendar events.
    # ============================================================================

    def calendar_tools
      [
        # ── get_calendar_events ──
        # Lists scheduled content events with flexible filtering options.
        ::RubyPi::Tool.define(
          name: "get_calendar_events",
          description: "List scheduled content and calendar events. Can filter by platform, status, date range.",
          category: :calendar,
          parameters: ::RubyPi::Schema.object(
            platform: ::RubyPi::Schema.string(
              "Filter by platform",
              enum: %w[linkedin twitter facebook instagram]
            ),
            status: ::RubyPi::Schema.string(
              "Filter by status",
              enum: %w[scheduled published failed]
            ),
            user_id: ::RubyPi::Schema.integer("Filter by user ID"),
            start_date: ::RubyPi::Schema.string("Start of date range", format: "date"),
            end_date: ::RubyPi::Schema.string("End of date range", format: "date"),
            upcoming: ::RubyPi::Schema.boolean("Only show upcoming events"),
            limit: ::RubyPi::Schema.integer("Max results (default: 20)")
          )
        ) do |args|
          events = @workspace.calendar_events
          events = events.by_platform(args[:platform]) if args[:platform].present?
          events = events.by_status(args[:status]) if args[:status].present?
          events = events.by_user(args[:user_id]) if args[:user_id].present?

          if args[:start_date].present? && args[:end_date].present?
            events = events.in_range(args[:start_date], args[:end_date])
          elsif args[:upcoming]
            events = events.upcoming
          end

          events = events.limit(args[:limit] || 20).order(scheduled_for: :asc)

          {
            events: events.map do |e|
              {
                id: e.id,
                title: e.title,
                platform: e.platform,
                status: e.status,
                scheduled_for: e.scheduled_for,
                user: e.user&.display_name || e.user&.email,
                campaign_id: e.campaign_id
              }
            end,
            total: events.count
          }
        end,

        # ── create_calendar_event ──
        # Schedules a new content post on the calendar. Requires title and scheduled_for.
        ::RubyPi::Tool.define(
          name: "create_calendar_event",
          description: "Schedule a new content post on the calendar.",
          category: :calendar,
          parameters: ::RubyPi::Schema.object(
            title: ::RubyPi::Schema.string("Post title", required: true),
            content: ::RubyPi::Schema.string("Post body content"),
            platform: ::RubyPi::Schema.string(
              "Target platform (default: linkedin)",
              enum: %w[linkedin twitter facebook instagram]
            ),
            scheduled_for: ::RubyPi::Schema.string("When to publish (ISO 8601)", format: "date-time", required: true),
            campaign_id: ::RubyPi::Schema.integer("Associate with a campaign")
          )
        ) do |args|
          event = @workspace.calendar_events.new(
            title: args[:title],
            body: args[:content],
            platform: args[:platform] || "linkedin",
            scheduled_for: args[:scheduled_for],
            status: "scheduled",
            campaign_id: args[:campaign_id],
            user: @user
          )

          if event.save
            { success: true, event: { id: event.id, title: event.title, scheduled_for: event.scheduled_for } }
          else
            { success: false, errors: event.errors.full_messages }
          end
        end,

        # ── update_calendar_event ──
        # Updates a scheduled calendar event. Can reschedule, change content, platform, or campaign.
        ::RubyPi::Tool.define(
          name: "update_calendar_event",
          description: "Update a scheduled calendar event. Can reschedule, change content, platform, or campaign association.",
          category: :calendar,
          parameters: ::RubyPi::Schema.object(
            event_id: ::RubyPi::Schema.string("The calendar event UUID", required: true),
            title: ::RubyPi::Schema.string("New title"),
            content: ::RubyPi::Schema.string("New post content"),
            platform: ::RubyPi::Schema.string(
              "Change target platform",
              enum: %w[linkedin twitter facebook instagram]
            ),
            scheduled_for: ::RubyPi::Schema.string("New publish datetime (ISO 8601)", format: "date-time"),
            campaign_id: ::RubyPi::Schema.string("Associate with a campaign UUID")
          )
        ) do |args|
          event = @workspace.calendar_events.find(args[:event_id])

          attrs = {}
          attrs[:title] = args[:title] if args[:title].present?
          attrs[:body] = args[:content] if args.key?(:content)
          attrs[:platform] = args[:platform] if args[:platform].present?
          attrs[:scheduled_for] = args[:scheduled_for] if args.key?(:scheduled_for)
          attrs[:campaign_id] = args[:campaign_id] if args.key?(:campaign_id)

          if event.update(attrs)
            {
              success: true,
              event: {
                id: event.id,
                title: event.title,
                platform: event.platform,
                scheduled_for: event.scheduled_for,
                status: event.status,
                updated_at: event.updated_at
              }
            }
          else
            { success: false, errors: event.errors.full_messages }
          end
        end,

        # ── delete_calendar_event ──
        # Cancels and permanently deletes a scheduled calendar event/post.
        ::RubyPi::Tool.define(
          name: "delete_calendar_event",
          description: "Cancel and delete a scheduled calendar event/post.",
          category: :calendar,
          parameters: ::RubyPi::Schema.object(
            event_id: ::RubyPi::Schema.string("The calendar event UUID to delete", required: true)
          )
        ) do |args|
          event = @workspace.calendar_events.find(args[:event_id])
          title = event.title
          scheduled = event.scheduled_for
          event.destroy!
          { success: true, message: "Calendar event '#{title}' (scheduled for #{scheduled}) deleted." }
        end
      ]
    end

    # ============================================================================
    # ANALYTICS — 3 tools
    # Engagement metrics, visitor session data, and gamification leaderboard.
    # ============================================================================

    def analytics_tools
      [
        # ── get_analytics ──
        # Returns workspace analytics summary including post performance and engagement metrics.
        ::RubyPi::Tool.define(
          name: "get_analytics",
          description: "Get workspace analytics summary including post performance, engagement metrics, and activity counts.",
          category: :analytics,
          parameters: ::RubyPi::Schema.object(
            start_date: ::RubyPi::Schema.string("Start of analytics period (default: 30 days ago)", format: "date"),
            end_date: ::RubyPi::Schema.string("End of analytics period (default: today)", format: "date")
          )
        ) do |args|
          period_start = (args[:start_date] || 30.days.ago).to_datetime
          period_end = (args[:end_date] || Time.current).to_datetime

          posts = @workspace.calendar_events
                            .where(status: :published)
                            .where(scheduled_for: period_start..period_end)

          total_likes = posts.sum("COALESCE((linkedin_metrics->>'likes')::int, 0)")
          total_comments = posts.sum("COALESCE((linkedin_metrics->>'comments')::int, 0)")
          total_shares = posts.sum("COALESCE((linkedin_metrics->>'shares')::int, 0)")

          {
            period: { start: period_start.iso8601, end: period_end.iso8601 },
            total_posts: posts.count,
            total_likes: total_likes,
            total_comments: total_comments,
            total_shares: total_shares,
            total_engagement: total_likes + total_comments + total_shares,
            active_campaigns: @workspace.campaigns.where(status: :active).count,
            team_members: @workspace.workspace_memberships.where(status: :active).count,
            drafts_count: @workspace.drafts.count,
            upcoming_events: @workspace.calendar_events.upcoming.count
          }
        end,

        # ── get_visitor_sessions ──
        # Returns recent website visitor sessions from the pixel tracking system (prospecting data).
        ::RubyPi::Tool.define(
          name: "get_visitor_sessions",
          description: "Get recent website visitor sessions from the pixel tracking system (prospecting data).",
          category: :analytics,
          parameters: ::RubyPi::Schema.object(
            since: ::RubyPi::Schema.string("Show sessions since this date (default: 7 days ago)", format: "date"),
            limit: ::RubyPi::Schema.integer("Max results (default: 20)")
          )
        ) do |args|
          since = args[:since].blank? ? 7.days.ago : VisitorSession.parse_since(args[:since])
          # ruby-pi reports a raise to the model as a failed tool result.
          raise ArgumentError, VisitorSession::UNREADABLE_SINCE unless since

          sessions = @workspace.visitor_sessions.seen_since(since).recent.limit(args[:limit] || 20)

          {
            sessions: sessions.map do |s|
              {
                id: s.id,
                visitor_id: s.visitor_id,
                company: s.company,
                referrer_source: s.referrer_source,
                page_view_count: s.page_view_count,
                first_seen_at: s.first_seen_at,
                last_seen_at: s.last_seen_at,
                created_at: s.created_at
              }
            end,
            total: sessions.count
          }
        end,

        # ── get_leaderboard ──
        # Returns the gamification leaderboard showing team member rankings by content performance.
        ::RubyPi::Tool.define(
          name: "get_leaderboard",
          description: "Get the gamification leaderboard showing team member rankings by content " \
                       "performance (posts published, engagement earned, amplification participation).",
          category: :analytics,
          parameters: ::RubyPi::Schema.object(
            period: ::RubyPi::Schema.string(
              "Time period for rankings (default: month)",
              enum: %w[week month quarter all_time]
            ),
            team_id: ::RubyPi::Schema.string("Filter to a specific team UUID"),
            limit: ::RubyPi::Schema.integer("Max results (default: 10)")
          )
        ) do |args|
          period = args[:period] || "month"
          scope = @workspace.leaderboard_entries.for_period(period)
          scope = scope.where(team_id: args[:team_id]) if args[:team_id].present?
          scope = scope.order(total_points: :desc).limit(args[:limit] || 10)

          {
            leaderboard: scope.map.with_index(1) do |entry, rank|
              {
                rank: rank,
                user_name: entry.user&.display_name || entry.user&.email,
                total_points: entry.total_points,
                posts_published: entry.posts_published,
                total_engagement: entry.total_engagement,
                amplification_actions: entry.amplification_actions
              }
            end,
            period: period,
            total_participants: scope.count
          }
        end
      ]
    end

    # ============================================================================
    # CONTENT — 3 tools
    # AI content generation, writing samples for brand voice, compose prompt templates.
    # ============================================================================

    def content_tools
      [
        # ── generate_content ──
        # Generates AI-powered social media content for a given topic and platform.
        # Delegates to Ai::ContentGenerationService for the actual LLM call.
        ::RubyPi::Tool.define(
          name: "generate_content",
          description: "Generate AI-powered social media content for a given topic and platform.",
          category: :content,
          parameters: ::RubyPi::Schema.object(
            topic: ::RubyPi::Schema.string("Topic or subject for the post", required: true),
            platform: ::RubyPi::Schema.string(
              "Target platform (default: linkedin)",
              enum: %w[linkedin twitter facebook instagram]
            ),
            tone: ::RubyPi::Schema.string(
              "Writing tone (default: professional)",
              enum: %w[professional casual friendly authoritative humorous]
            ),
            length: ::RubyPi::Schema.string(
              "Post length (default: medium)",
              enum: %w[short medium long]
            )
          )
        ) do |args|
          service = Ai::ContentGenerationService.new
          result = service.generate_post(
            platform: args[:platform] || "linkedin",
            topic: args[:topic],
            tone: args[:tone] || "professional",
            length: args[:length] || "medium",
            workspace: @workspace,
            user: @user
          )

          { content: result[:content], tokens_used: result[:tokens_used] }
        end,

        # ── get_writing_samples ──
        # Lists writing samples that define the workspace's brand voice and style.
        # Use these to understand the desired tone before generating content.
        ::RubyPi::Tool.define(
          name: "get_writing_samples",
          description: "List writing samples that define the workspace's brand voice and writing style. " \
                       "Use these samples to understand the desired tone before generating content.",
          category: :content,
          parameters: ::RubyPi::Schema.object(
            limit: ::RubyPi::Schema.integer("Max results (default: 20)")
          )
        ) do |args|
          samples = @workspace.writing_samples.limit(args[:limit] || 20).order(created_at: :desc)

          {
            writing_samples: samples.map do |s|
              {
                id: s.id,
                title: s.title,
                content: s.content,
                platform: s.platform,
                created_at: s.created_at
              }
            end,
            total: samples.count
          }
        end,

        # ── get_compose_prompts ──
        # Lists saved compose prompt templates for content generation.
        # These are reusable prompts with pre-configured tone, structure, and platform settings.
        ::RubyPi::Tool.define(
          name: "get_compose_prompts",
          description: "List saved compose prompt templates for content generation. These are reusable " \
                       "prompts with pre-configured tone, structure, and platform settings.",
          category: :content,
          parameters: ::RubyPi::Schema.object(
            limit: ::RubyPi::Schema.integer("Max results (default: 20)")
          )
        ) do |args|
          prompts = @workspace.compose_prompts.limit(args[:limit] || 20).order(created_at: :desc)

          {
            compose_prompts: prompts.map do |p|
              {
                id: p.id,
                title: p.title,
                prompt_text: p.prompt_text,
                platform: p.platform,
                tone: p.tone,
                length: p.length,
                created_at: p.created_at
              }
            end,
            total: prompts.count
          }
        end
      ]
    end

    # ============================================================================
    # ICPs — 2 tools
    # Manage Ideal Customer Profiles for content targeting.
    # ============================================================================

    def icp_tools
      [
        # ── get_icps ──
        # Lists Ideal Customer Profiles with optional name search.
        ::RubyPi::Tool.define(
          name: "get_icps",
          description: "List Ideal Customer Profiles (ICPs) configured for the workspace.",
          category: :icps,
          parameters: ::RubyPi::Schema.object(
            search: ::RubyPi::Schema.string("Search ICPs by name"),
            limit: ::RubyPi::Schema.integer("Max results (default: 50)")
          )
        ) do |args|
          icps = @workspace.icps
          icps = icps.search_by_name(args[:search]) if args[:search].present?
          icps = icps.limit(args[:limit] || 50).order(name: :asc)

          {
            icps: icps.map do |i|
              {
                id: i.id,
                name: i.name,
                description: i.description,
                job_titles: i.job_titles,
                company_size: i.company_size,
                seniority_level: i.seniority_level,
                campaigns_count: i.campaigns.count
              }
            end,
            total: icps.count
          }
        end,

        # ── create_icp ──
        # Creates a new Ideal Customer Profile with name (required) and optional targeting details.
        ::RubyPi::Tool.define(
          name: "create_icp",
          description: "Create a new Ideal Customer Profile (ICP).",
          category: :icps,
          parameters: ::RubyPi::Schema.object(
            name: ::RubyPi::Schema.string("ICP name", required: true),
            description: ::RubyPi::Schema.string("Detailed description of this ICP"),
            job_titles: ::RubyPi::Schema.string("Target job titles"),
            company_size: ::RubyPi::Schema.string("Target company size range"),
            seniority_level: ::RubyPi::Schema.string("Target seniority level"),
            department: ::RubyPi::Schema.string("Target department"),
            pain_points: ::RubyPi::Schema.string("Key pain points of this ICP"),
            goals: ::RubyPi::Schema.string("Goals of this ICP")
          )
        ) do |args|
          icp = @workspace.icps.new(
            name: args[:name],
            description: args[:description],
            job_titles: args[:job_titles],
            company_size: args[:company_size],
            seniority_level: args[:seniority_level],
            department: args[:department],
            pain_points: args[:pain_points],
            goals: args[:goals],
            created_by_id: @user.id
          )

          if icp.save
            { success: true, icp: { id: icp.id, name: icp.name } }
          else
            { success: false, errors: icp.errors.full_messages }
          end
        end
      ]
    end

    # ============================================================================
    # LINKEDIN — 5 tools
    # LinkedIn-specific actions: direct posting, conversation replies, amplification.
    # ============================================================================

    def linkedin_tools
      [
        # ── linkedin_direct_post ──
        # Creates and immediately publishes a post to LinkedIn in one step.
        # This is a convenience tool that creates a draft and publishes it.
        # Requires an active LinkedIn integration. Use get_integrations to verify first.
        ::RubyPi::Tool.define(
          name: "linkedin_direct_post",
          description: "Create and immediately publish a post to LinkedIn in one step. " \
                       "This is a convenience tool that creates a draft and publishes it. " \
                       "Requires an active LinkedIn integration. Use get_integrations to verify first.",
          category: :linkedin,
          parameters: ::RubyPi::Schema.object(
            content: ::RubyPi::Schema.string("Post content to publish", required: true),
            author_type: ::RubyPi::Schema.string(
              "Publish as personal profile (member) or company page (organization). Default: member.",
              enum: %w[member organization]
            ),
            campaign_id: ::RubyPi::Schema.string("Associate with a campaign UUID"),
            integration_id: ::RubyPi::Schema.string("Specific LinkedIn integration UUID (optional)")
          )
        ) do |args|
          integration = if args[:integration_id].present?
                          @workspace.integrations.find(args[:integration_id])
                        else
                          @workspace.integrations.where(platform: "linkedin", status: :active).first
                        end

          raise "No active LinkedIn integration found. Connect LinkedIn first." unless integration

          # Create the draft and publish immediately
          draft = @workspace.drafts.create!(
            content: args[:content],
            platform: "linkedin",
            campaign_id: args[:campaign_id],
            user: @user,
            integration_id: integration.id,
            status: :publishing
          )

          author_type = args[:author_type] || "member"
          PublishLinkedinPostJob.perform_later(draft, author_type: author_type)

          {
            success: true,
            draft: { id: draft.id, platform: "linkedin", status: "publishing" },
            integration: integration.account_name,
            message: "Post is being published to LinkedIn as #{author_type}. It may take a moment to appear."
          }
        end,

        # ── reply_to_linkedin_conversation ──
        # Sends a reply in a LinkedIn messaging conversation.
        # Requires an active LinkedIn integration.
        ::RubyPi::Tool.define(
          name: "reply_to_linkedin_conversation",
          description: "Send a reply in a LinkedIn messaging conversation. Requires an active LinkedIn integration.",
          category: :linkedin,
          parameters: ::RubyPi::Schema.object(
            conversation_id: ::RubyPi::Schema.string("LinkedIn conversation ID", required: true),
            message: ::RubyPi::Schema.string("Reply message text", required: true)
          )
        ) do |args|
          integration = @workspace.integrations.where(platform: "linkedin", status: :active).first
          raise "No active LinkedIn integration found" unless integration

          # Delegate to the LinkedIn messaging service
          Integrations::LinkedinMessagingService.new(
            workspace: @workspace,
            integration: integration
          ).reply(
            conversation_id: args[:conversation_id],
            message: args[:message]
          )

          { success: true, message: "Reply sent to LinkedIn conversation #{args[:conversation_id]}" }
        end,

        # ── get_amplification_posts ──
        # Lists posts in the amplification queue. Amplification posts are content shared
        # with team members for coordinated engagement (likes, comments, reshares).
        ::RubyPi::Tool.define(
          name: "get_amplification_posts",
          description: "List posts in the amplification queue. Amplification posts are content shared " \
                       "with team members for coordinated engagement (likes, comments, reshares).",
          category: :linkedin,
          parameters: ::RubyPi::Schema.object(
            status: ::RubyPi::Schema.string(
              "Filter by amplification status",
              enum: %w[active completed expired]
            ),
            limit: ::RubyPi::Schema.integer("Max results (default: 20)")
          )
        ) do |args|
          posts = @workspace.amplification_posts
          posts = posts.where(status: args[:status]) if args[:status].present?
          posts = posts.limit(args[:limit] || 20).order(created_at: :desc)

          {
            amplification_posts: posts.map do |p|
              {
                id: p.id,
                content_preview: p.content_preview&.truncate(200),
                platform: p.platform,
                status: p.status,
                participants_count: p.participants.count,
                post_url: p.post_url,
                created_at: p.created_at
              }
            end,
            total: posts.count
          }
        end,

        # ── create_amplification_post ──
        # Adds a post to the amplification queue for team members to engage with.
        # Requires the original post/calendar event ID.
        ::RubyPi::Tool.define(
          name: "create_amplification_post",
          description: "Add a post to the amplification queue for team members to engage with " \
                       "(like, comment, reshare). Requires the original post/calendar event ID.",
          category: :linkedin,
          parameters: ::RubyPi::Schema.object(
            calendar_event_id: ::RubyPi::Schema.string(
              "UUID of the published post/calendar event to amplify",
              required: true
            ),
            platform: ::RubyPi::Schema.string(
              "Platform the post is on (default: linkedin)",
              enum: %w[linkedin twitter]
            ),
            content_preview: ::RubyPi::Schema.string("Preview text for team members"),
            message: ::RubyPi::Schema.string("Optional message to team about how to engage"),
            post_url: ::RubyPi::Schema.string("Public URL of the live post")
          )
        ) do |args|
          event = @workspace.calendar_events.find(args[:calendar_event_id])

          amp_post = @workspace.amplification_posts.new(
            calendar_event: event,
            platform: args[:platform] || event.platform || "linkedin",
            content_preview: args[:content_preview] || event.body&.truncate(200),
            message: args[:message],
            post_url: args[:post_url],
            status: "active",
            created_by: @user
          )

          if amp_post.save
            { success: true, amplification_post: { id: amp_post.id, status: amp_post.status, platform: amp_post.platform } }
          else
            { success: false, errors: amp_post.errors.full_messages }
          end
        end,

        # ── join_amplification_post ──
        # Joins an amplification post as a participant, signaling that you will engage
        # with the post (like, comment, or reshare it).
        ::RubyPi::Tool.define(
          name: "join_amplification_post",
          description: "Join an amplification post as a participant, signaling that you will engage " \
                       "with the post (like, comment, or reshare it).",
          category: :linkedin,
          parameters: ::RubyPi::Schema.object(
            amplification_post_id: ::RubyPi::Schema.string(
              "UUID of the amplification post to join",
              required: true
            )
          )
        ) do |args|
          amp_post = @workspace.amplification_posts.find(args[:amplification_post_id])
          amp_post.participants.find_or_create_by(user: @user)

          {
            success: true,
            message: "Joined amplification for '#{amp_post.content_preview&.truncate(50)}'",
            participants_count: amp_post.participants.count
          }
        end
      ]
    end

    # ============================================================================
    # WORKSPACE — 7 tools
    # Industries, products, team members, assets, notifications, integrations, onboarding.
    # ============================================================================

    def workspace_tools
      [
        # ── get_industries ──
        # Lists industries configured for the workspace with optional name search.
        ::RubyPi::Tool.define(
          name: "get_industries",
          description: "List industries configured for the workspace.",
          category: :workspace,
          parameters: ::RubyPi::Schema.object(
            search: ::RubyPi::Schema.string("Search industries by name"),
            limit: ::RubyPi::Schema.integer("Max results (default: 50)")
          )
        ) do |args|
          industries = @workspace.industries
          industries = industries.search_by_name(args[:search]) if args[:search].present?
          industries = industries.limit(args[:limit] || 50).order(name: :asc)

          {
            industries: industries.map do |i|
              {
                id: i.id,
                name: i.name,
                description: i.description,
                campaigns_count: i.campaigns.count
              }
            end,
            total: industries.count
          }
        end,

        # ── get_products ──
        # Lists products configured for the workspace with optional name search.
        ::RubyPi::Tool.define(
          name: "get_products",
          description: "List products configured for the workspace.",
          category: :workspace,
          parameters: ::RubyPi::Schema.object(
            search: ::RubyPi::Schema.string("Search products by name"),
            limit: ::RubyPi::Schema.integer("Max results (default: 50)")
          )
        ) do |args|
          products = @workspace.products
          products = products.search_by_name(args[:search]) if args[:search].present?
          products = products.limit(args[:limit] || 50).order(name: :asc)

          {
            products: products.map do |p|
              {
                id: p.id,
                name: p.name,
                description: p.description,
                url: p.url,
                category: p.category
              }
            end,
            total: products.count
          }
        end,

        # ── get_team_members ──
        # Lists active workspace team members with optional role filtering.
        ::RubyPi::Tool.define(
          name: "get_team_members",
          description: "List workspace team members and their roles.",
          category: :workspace,
          parameters: ::RubyPi::Schema.object(
            role: ::RubyPi::Schema.string(
              "Filter by workspace role",
              enum: %w[admin member]
            )
          )
        ) do |args|
          memberships = @workspace.workspace_memberships.includes(:user).where(status: :active)
          memberships = memberships.where(role: args[:role]) if args[:role].present?

          {
            members: memberships.map do |m|
              {
                id: m.user.id,
                display_name: m.user.display_name || m.user.email,
                email: m.user.email,
                role: m.role,
                joined_at: m.created_at
              }
            end,
            total: memberships.count
          }
        end,

        # ── get_assets ──
        # Lists uploaded assets (images, documents, etc.) with optional type filtering.
        ::RubyPi::Tool.define(
          name: "get_assets",
          description: "List uploaded assets (images, documents, etc.) in the workspace.",
          category: :workspace,
          parameters: ::RubyPi::Schema.object(
            type: ::RubyPi::Schema.string("Filter by asset type (e.g. image, document, video)"),
            limit: ::RubyPi::Schema.integer("Max results (default: 20)")
          )
        ) do |args|
          assets = @workspace.assets
          assets = assets.where(asset_type: args[:type]) if args[:type].present?
          assets = assets.limit(args[:limit] || 20).order(created_at: :desc)

          {
            assets: assets.map do |a|
              {
                id: a.id,
                filename: a.filename,
                asset_type: a.asset_type,
                file_size: a.file_size,
                uploaded_by: a.uploader&.display_name || a.uploader&.email,
                created_at: a.created_at
              }
            end,
            total: assets.count
          }
        end,

        # ── get_notifications ──
        # Returns recent notifications for the current user with optional unread filter.
        ::RubyPi::Tool.define(
          name: "get_notifications",
          description: "Get recent notifications for the current user.",
          category: :workspace,
          parameters: ::RubyPi::Schema.object(
            unread_only: ::RubyPi::Schema.boolean("Only show unread notifications"),
            limit: ::RubyPi::Schema.integer("Max results (default: 10)")
          )
        ) do |args|
          notifications = @workspace.notifications.where(user: @user)
          notifications = notifications.unread if args[:unread_only]
          notifications = notifications.limit(args[:limit] || 10).order(created_at: :desc)

          {
            notifications: notifications.map do |n|
              {
                id: n.id,
                title: n.title,
                notification_type: n.notification_type,
                read: n.read?,
                created_at: n.created_at
              }
            end,
            unread_count: @workspace.notifications.where(user: @user).unread.count
          }
        end,

        # ── get_integrations ──
        # Lists connected social platform integrations and their status.
        # Shows which platforms are connected, active, and available for publishing.
        # Check this before attempting to publish a draft.
        ::RubyPi::Tool.define(
          name: "get_integrations",
          description: "List connected social platform integrations and their status. " \
                       "Shows which platforms (LinkedIn, Twitter, Slack) are connected, active, " \
                       "and available for publishing. Check this before attempting to publish a draft.",
          category: :workspace,
          parameters: ::RubyPi::Schema.object(
            platform: ::RubyPi::Schema.string(
              "Filter by specific platform",
              enum: %w[linkedin twitter slack]
            )
          )
        ) do |args|
          scope = @workspace.integrations
          scope = scope.where(platform: args[:platform]) if args[:platform].present?

          {
            integrations: scope.map do |i|
              {
                id: i.id,
                platform: i.platform,
                status: i.status,
                account_name: i.account_name,
                connected_at: i.created_at,
                last_synced_at: i.last_synced_at
              }
            end,
            total: scope.count
          }
        end,

        # ── get_onboarding_status ──
        # Checks onboarding progress for the workspace. Shows which setup steps are
        # completed and what remains (connect LinkedIn, add team members, etc.).
        ::RubyPi::Tool.define(
          name: "get_onboarding_status",
          description: "Check onboarding progress for the workspace. Shows which setup steps are " \
                       "completed and what remains (connect LinkedIn, add team members, etc.).",
          category: :workspace,
          parameters: ::RubyPi::Schema.object
        ) do |_args|
          onboarding = @workspace.onboarding
          checklist = @workspace.checklist_items

          {
            completed: onboarding&.completed?,
            progress_percentage: onboarding&.progress_percentage || 0,
            checklist: checklist.map do |item|
              {
                name: item.name,
                description: item.description,
                completed: item.completed?,
                completed_at: item.completed_at
              }
            end
          }
        end
      ]
    end
  end
end
