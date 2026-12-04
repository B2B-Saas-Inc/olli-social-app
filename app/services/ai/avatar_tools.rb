# frozen_string_literal: true

module Ai
  class AvatarTools
    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def tool_definitions
      [
        # Existing 18 tools
        get_campaigns_definition,
        create_campaign_definition,
        update_campaign_definition,
        delete_campaign_definition,
        get_calendar_events_definition,
        create_calendar_event_definition,
        get_drafts_definition,
        create_draft_definition,
        get_analytics_definition,
        get_icps_definition,
        create_icp_definition,
        get_industries_definition,
        get_products_definition,
        get_team_members_definition,
        get_assets_definition,
        generate_content_definition,
        get_visitor_sessions_definition,
        get_notifications_definition,

        # Sprint 1: Write Gaps (6 new)
        publish_draft_definition,
        update_draft_definition,
        delete_draft_definition,
        update_calendar_event_definition,
        delete_calendar_event_definition,
        get_integrations_definition,

        # Sprint 2: Feature Parity (8 new)
        get_amplification_posts_definition,
        create_amplification_post_definition,
        join_amplification_post_definition,
        get_leaderboard_definition,
        get_writing_samples_definition,
        get_compose_prompts_definition,
        get_draft_definition,
        linkedin_direct_post_definition,

        # Sprint 5: Cross-System (2 new)
        reply_to_linkedin_conversation_definition,
        get_onboarding_status_definition
      ]
    end

    def execute(tool_name, input)
      case tool_name
      when "get_campaigns" then get_campaigns(input)
      when "create_campaign" then create_campaign(input)
      when "update_campaign" then update_campaign(input)
      when "delete_campaign" then delete_campaign(input)
      when "get_calendar_events" then get_calendar_events(input)
      when "create_calendar_event" then create_calendar_event(input)
      when "get_drafts" then get_drafts(input)
      when "create_draft" then create_draft(input)
      when "get_analytics" then get_analytics(input)
      when "get_icps" then get_icps(input)
      when "create_icp" then create_icp(input)
      when "get_industries" then get_industries(input)
      when "get_products" then get_products(input)
      when "get_team_members" then get_team_members(input)
      when "get_assets" then get_assets(input)
      when "generate_content" then generate_content(input)
      when "get_visitor_sessions" then get_visitor_sessions(input)
      when "get_notifications" then get_notifications(input)
      # Sprint 1: Write Gaps
      when "publish_draft" then publish_draft(input)
      when "update_draft" then update_draft(input)
      when "delete_draft" then delete_draft(input)
      when "update_calendar_event" then update_calendar_event(input)
      when "delete_calendar_event" then delete_calendar_event(input)
      when "get_integrations" then get_integrations(input)
      # Sprint 2: Feature Parity
      when "get_amplification_posts" then get_amplification_posts(input)
      when "create_amplification_post" then create_amplification_post(input)
      when "join_amplification_post" then join_amplification_post(input)
      when "get_leaderboard" then get_leaderboard(input)
      when "get_writing_samples" then get_writing_samples(input)
      when "get_compose_prompts" then get_compose_prompts(input)
      when "get_draft" then get_draft(input)
      when "linkedin_direct_post" then linkedin_direct_post(input)
      # Sprint 5: Cross-System
      when "reply_to_linkedin_conversation" then reply_to_linkedin_conversation(input)
      when "get_onboarding_status" then get_onboarding_status(input)
      else
        { error: "Unknown tool: #{tool_name}" }
      end
    rescue StandardError => e
      Rails.logger.error("[AvatarTools] Error executing #{tool_name}: #{e.message}")
      { error: e.message }
    end

    private

    # ── Tool Implementations ──

    def get_campaigns(input)
      campaigns = @workspace.campaigns.includes(:creator, :teams, :icps, :industries)
      campaigns = campaigns.by_status(input["status"]) if input["status"].present?
      campaigns = campaigns.for_team(input["team_id"]) if input["team_id"].present?
      campaigns = campaigns.limit(input["limit"] || 20)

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
    end

    def create_campaign(input)
      campaign = @workspace.campaigns.new(
        title: input["title"],
        description: input["description"],
        purpose: input["purpose"] || "awareness",
        status: input["status"] || "draft",
        start_date: input["start_date"],
        end_date: input["end_date"],
        created_by_id: @user.id
      )

      if campaign.save
        CampaignTeam.create(campaign: campaign, team_id: input["team_id"]) if input["team_id"].present?
        { success: true, campaign: { id: campaign.id, title: campaign.title, status: campaign.status } }
      else
        { success: false, errors: campaign.errors.full_messages }
      end
    end

    def update_campaign(input)
      campaign = @workspace.campaigns.find(input["id"])

      attrs = {}
      attrs[:title] = input["title"] if input["title"].present?
      attrs[:description] = input["description"] if input.key?("description")
      attrs[:purpose] = input["purpose"] if input["purpose"].present?
      attrs[:status] = input["status"] if input["status"].present?
      attrs[:start_date] = input["start_date"] if input.key?("start_date")
      attrs[:end_date] = input["end_date"] if input.key?("end_date")

      if campaign.update(attrs)
        { success: true, campaign: { id: campaign.id, title: campaign.title, status: campaign.status } }
      else
        { success: false, errors: campaign.errors.full_messages }
      end
    end

    def delete_campaign(input)
      campaign = @workspace.campaigns.find(input["id"])
      campaign.update!(status: :archived)
      { success: true, message: "Campaign '#{campaign.title}' archived." }
    end

    def get_calendar_events(input)
      events = @workspace.calendar_events
      events = events.by_platform(input["platform"]) if input["platform"].present?
      events = events.by_status(input["status"]) if input["status"].present?
      events = events.by_user(input["user_id"]) if input["user_id"].present?

      if input["start_date"].present? && input["end_date"].present?
        events = events.in_range(input["start_date"], input["end_date"])
      elsif input["upcoming"]
        events = events.upcoming
      end

      events = events.limit(input["limit"] || 20).order(scheduled_for: :asc)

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
    end

    def create_calendar_event(input)
      event = @workspace.calendar_events.new(
        title: input["title"],
        body: input["content"],
        platform: input["platform"] || "linkedin",
        scheduled_for: input["scheduled_for"],
        status: "scheduled",
        campaign_id: input["campaign_id"],
        user: @user
      )

      if event.save
        { success: true, event: { id: event.id, title: event.title, scheduled_for: event.scheduled_for } }
      else
        { success: false, errors: event.errors.full_messages }
      end
    end

    def get_drafts(input)
      drafts = @workspace.drafts
      drafts = drafts.where(campaign_id: input["campaign_id"]) if input["campaign_id"].present?
      drafts = drafts.where(user_id: input["user_id"]) if input["user_id"].present?
      drafts = drafts.limit(input["limit"] || 20).order(updated_at: :desc)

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
    end

    def create_draft(input)
      draft = @workspace.drafts.new(
        content: input["content"],
        platform: input["platform"] || "linkedin",
        campaign_id: input["campaign_id"],
        scheduled_for: input["scheduled_for"],
        user: @user
      )

      if draft.save
        { success: true, draft: { id: draft.id, platform: draft.platform } }
      else
        { success: false, errors: draft.errors.full_messages }
      end
    end

    def get_analytics(input)
      period_start = (input["start_date"] || 30.days.ago).to_datetime
      period_end = (input["end_date"] || Time.current).to_datetime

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
    end

    def get_icps(input)
      icps = @workspace.icps
      icps = icps.search_by_name(input["search"]) if input["search"].present?
      icps = icps.limit(input["limit"] || 50).order(name: :asc)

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
    end

    def create_icp(input)
      icp = @workspace.icps.new(
        name: input["name"],
        description: input["description"],
        job_titles: input["job_titles"],
        company_size: input["company_size"],
        seniority_level: input["seniority_level"],
        department: input["department"],
        pain_points: input["pain_points"],
        goals: input["goals"],
        created_by_id: @user.id
      )

      if icp.save
        { success: true, icp: { id: icp.id, name: icp.name } }
      else
        { success: false, errors: icp.errors.full_messages }
      end
    end

    def get_industries(input)
      industries = @workspace.industries
      industries = industries.search_by_name(input["search"]) if input["search"].present?
      industries = industries.limit(input["limit"] || 50).order(name: :asc)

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
    end

    def get_products(input)
      products = @workspace.products
      products = products.search_by_name(input["search"]) if input["search"].present?
      products = products.limit(input["limit"] || 50).order(name: :asc)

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
    end

    def get_team_members(input)
      memberships = @workspace.workspace_memberships.includes(:user).where(status: :active)
      memberships = memberships.where(role: input["role"]) if input["role"].present?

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
    end

    def get_assets(input)
      assets = @workspace.assets
      assets = assets.where(asset_type: input["type"]) if input["type"].present?
      assets = assets.limit(input["limit"] || 20).order(created_at: :desc)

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
    end

    def generate_content(input)
      service = Ai::ContentGenerationService.new
      result = service.generate_post(
        platform: input["platform"] || "linkedin",
        topic: input["topic"],
        tone: input["tone"] || "professional",
        length: input["length"] || "medium",
        workspace: @workspace,
        user: @user
      )

      { content: result[:content], tokens_used: result[:tokens_used] }
    rescue StandardError => e
      { error: "Content generation failed: #{e.message}" }
    end

    def get_visitor_sessions(input)
      since = input["since"].blank? ? 7.days.ago : VisitorSession.parse_since(input["since"])
      return { error: VisitorSession::UNREADABLE_SINCE } unless since

      sessions = @workspace.visitor_sessions.seen_since(since).recent.limit(input["limit"] || 20)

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
    end

    def get_notifications(input)
      notifications = @workspace.notifications.where(user: @user)
      notifications = notifications.unread if input["unread_only"]
      notifications = notifications.limit(input["limit"] || 10).order(created_at: :desc)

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
    end

    # ── Sprint 1: Write Gap Tools ──

    def publish_draft(input)
      draft = @workspace.drafts.find(input["draft_id"])

      integration = if input["integration_id"].present?
                      @workspace.integrations.find(input["integration_id"])
                    else
                      @workspace.integrations.where(platform: draft.platform, status: :active).first
                    end

      raise "No active #{draft.platform} integration found. Connect #{draft.platform} first." unless integration

      author_type = input["author_type"] || "member"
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
    rescue ActiveRecord::RecordNotFound
      { error: "Draft not found with ID: #{input["draft_id"]}" }
    end

    def update_draft(input)
      draft = @workspace.drafts.find(input["draft_id"])

      attrs = {}
      attrs[:content] = input["content"] if input.key?("content")
      attrs[:platform] = input["platform"] if input["platform"].present?
      attrs[:campaign_id] = input["campaign_id"] if input.key?("campaign_id")
      attrs[:scheduled_for] = input["scheduled_for"] if input.key?("scheduled_for")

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
    end

    def delete_draft(input)
      draft = @workspace.drafts.find(input["draft_id"])
      title = draft.content&.truncate(50)
      draft.destroy!
      { success: true, message: "Draft deleted: '#{title}'" }
    end

    def update_calendar_event(input)
      event = @workspace.calendar_events.find(input["event_id"])

      attrs = {}
      attrs[:title] = input["title"] if input["title"].present?
      attrs[:body] = input["content"] if input.key?("content")
      attrs[:platform] = input["platform"] if input["platform"].present?
      attrs[:scheduled_for] = input["scheduled_for"] if input.key?("scheduled_for")
      attrs[:campaign_id] = input["campaign_id"] if input.key?("campaign_id")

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
    end

    def delete_calendar_event(input)
      event = @workspace.calendar_events.find(input["event_id"])
      title = event.title
      scheduled = event.scheduled_for
      event.destroy!
      { success: true, message: "Calendar event '#{title}' (scheduled for #{scheduled}) deleted." }
    end

    def get_integrations(input)
      scope = @workspace.integrations
      scope = scope.where(platform: input["platform"]) if input["platform"].present?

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
    end

    # ── Sprint 2: Feature Parity Tools ──

    def get_amplification_posts(input)
      posts = @workspace.amplification_posts
      posts = posts.where(status: input["status"]) if input["status"].present?
      posts = posts.limit(input["limit"] || 20).order(created_at: :desc)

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
    end

    def create_amplification_post(input)
      event = @workspace.calendar_events.find(input["calendar_event_id"])

      amp_post = @workspace.amplification_posts.new(
        calendar_event: event,
        platform: input["platform"] || event.platform || "linkedin",
        content_preview: input["content_preview"] || event.body&.truncate(200),
        message: input["message"],
        post_url: input["post_url"],
        status: "active",
        created_by: @user
      )

      if amp_post.save
        { success: true, amplification_post: { id: amp_post.id, status: amp_post.status, platform: amp_post.platform } }
      else
        { success: false, errors: amp_post.errors.full_messages }
      end
    end

    def join_amplification_post(input)
      amp_post = @workspace.amplification_posts.find(input["amplification_post_id"])

      amp_post.participants.find_or_create_by(user: @user)

      {
        success: true,
        message: "Joined amplification for '#{amp_post.content_preview&.truncate(50)}'",
        participants_count: amp_post.participants.count
      }
    rescue ActiveRecord::RecordNotFound
      { error: "Amplification post not found" }
    end

    def get_leaderboard(input)
      period = input["period"] || "month"
      scope = @workspace.leaderboard_entries.for_period(period)
      scope = scope.where(team_id: input["team_id"]) if input["team_id"].present?
      scope = scope.order(total_points: :desc).limit(input["limit"] || 10)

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

    def get_writing_samples(input)
      samples = @workspace.writing_samples.limit(input["limit"] || 20).order(created_at: :desc)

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
    end

    def get_compose_prompts(input)
      prompts = @workspace.compose_prompts.limit(input["limit"] || 20).order(created_at: :desc)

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

    def get_draft(input)
      draft = @workspace.drafts.find(input["draft_id"])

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
    end

    def linkedin_direct_post(input)
      integration = if input["integration_id"].present?
                      @workspace.integrations.find(input["integration_id"])
                    else
                      @workspace.integrations.where(platform: "linkedin", status: :active).first
                    end

      raise "No active LinkedIn integration found. Connect LinkedIn first." unless integration

      # Create the draft
      draft = @workspace.drafts.create!(
        content: input["content"],
        platform: "linkedin",
        campaign_id: input["campaign_id"],
        user: @user,
        integration_id: integration.id,
        status: :publishing
      )

      # Publish immediately
      author_type = input["author_type"] || "member"
      PublishLinkedinPostJob.perform_later(draft, author_type: author_type)

      {
        success: true,
        draft: { id: draft.id, platform: "linkedin", status: "publishing" },
        integration: integration.account_name,
        message: "Post is being published to LinkedIn as #{author_type}. It may take a moment to appear."
      }
    rescue ActiveRecord::RecordNotFound
      { error: "Integration not found" }
    end

    # ── Sprint 5: Cross-System Tools ──

    def reply_to_linkedin_conversation(input)
      integration = @workspace.integrations.where(platform: "linkedin", status: :active).first
      raise "No active LinkedIn integration found" unless integration

      # Delegate to the LinkedIn messaging service
      Integrations::LinkedinMessagingService.new(
        workspace: @workspace,
        integration: integration
      ).reply(
        conversation_id: input["conversation_id"],
        message: input["message"]
      )

      { success: true, message: "Reply sent to LinkedIn conversation #{input["conversation_id"]}" }
    end

    def get_onboarding_status(_input)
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

    # ── Tool JSON Schema Definitions ──

    def get_campaigns_definition
      {
        name: "get_campaigns",
        description: "List campaigns in the workspace. Can filter by status, team, or limit results.",
        parameters: {
          type: "object",
          properties: {
            status: { type: "string", enum: %w[draft active completed archived], description: "Filter by campaign status" },
            team_id: { type: "integer", description: "Filter by team ID" },
            limit: { type: "integer", description: "Max number of campaigns to return (default: 20)" }
          }
        }
      }
    end

    def create_campaign_definition
      {
        name: "create_campaign",
        description: "Create a new campaign in the workspace.",
        parameters: {
          type: "object",
          properties: {
            title: { type: "string", description: "Campaign title (required)" },
            description: { type: "string", description: "Campaign description" },
            purpose: { type: "string", enum: %w[awareness conversion engagement other], description: "Campaign purpose" },
            status: { type: "string", enum: %w[draft active], description: "Initial status (default: draft)" },
            start_date: { type: "string", format: "date", description: "Campaign start date (YYYY-MM-DD)" },
            end_date: { type: "string", format: "date", description: "Campaign end date (YYYY-MM-DD)" },
            team_id: { type: "integer", description: "Assign to team by ID" }
          },
          required: ["title"]
        }
      }
    end

    def update_campaign_definition
      {
        name: "update_campaign",
        description: "Update an existing campaign. Can change title, description, purpose, status, or dates.",
        parameters: {
          type: "object",
          properties: {
            id: { type: "string", description: "Campaign ID (required)" },
            title: { type: "string", description: "New campaign title" },
            description: { type: "string", description: "New campaign description" },
            purpose: { type: "string", enum: %w[awareness conversion engagement nurture], description: "Campaign purpose" },
            status: { type: "string", enum: %w[draft active completed archived], description: "Campaign status" },
            start_date: { type: "string", format: "date", description: "Campaign start date (YYYY-MM-DD)" },
            end_date: { type: "string", format: "date", description: "Campaign end date (YYYY-MM-DD)" }
          },
          required: ["id"]
        }
      }
    end

    def delete_campaign_definition
      {
        name: "delete_campaign",
        description: "Archive (soft-delete) a campaign by ID.",
        parameters: {
          type: "object",
          properties: {
            id: { type: "string", description: "Campaign ID to archive (required)" }
          },
          required: ["id"]
        }
      }
    end

    def get_calendar_events_definition
      {
        name: "get_calendar_events",
        description: "List scheduled content and calendar events. Can filter by platform, status, date range.",
        parameters: {
          type: "object",
          properties: {
            platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Filter by platform" },
            status: { type: "string", enum: %w[scheduled published failed], description: "Filter by status" },
            user_id: { type: "integer", description: "Filter by user ID" },
            start_date: { type: "string", format: "date", description: "Start of date range" },
            end_date: { type: "string", format: "date", description: "End of date range" },
            upcoming: { type: "boolean", description: "Only show upcoming events" },
            limit: { type: "integer", description: "Max results (default: 20)" }
          }
        }
      }
    end

    def create_calendar_event_definition
      {
        name: "create_calendar_event",
        description: "Schedule a new content post on the calendar.",
        parameters: {
          type: "object",
          properties: {
            title: { type: "string", description: "Post title (required)" },
            content: { type: "string", description: "Post body content" },
            platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Target platform (default: linkedin)" },
            scheduled_for: { type: "string", format: "date-time", description: "When to publish (ISO 8601)" },
            campaign_id: { type: "integer", description: "Associate with a campaign" }
          },
          required: %w[title scheduled_for]
        }
      }
    end

    def get_drafts_definition
      {
        name: "get_drafts",
        description: "List content drafts in the workspace.",
        parameters: {
          type: "object",
          properties: {
            campaign_id: { type: "integer", description: "Filter by campaign ID" },
            user_id: { type: "integer", description: "Filter by author user ID" },
            limit: { type: "integer", description: "Max results (default: 20)" }
          }
        }
      }
    end

    def create_draft_definition
      {
        name: "create_draft",
        description: "Create a new content draft.",
        parameters: {
          type: "object",
          properties: {
            content: { type: "string", description: "Draft body content (required)" },
            platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Target platform (default: linkedin)" },
            campaign_id: { type: "string", description: "Associate with a campaign" },
            scheduled_for: { type: "string", format: "date-time", description: "When to publish (ISO 8601)" }
          },
          required: ["content"]
        }
      }
    end

    def get_analytics_definition
      {
        name: "get_analytics",
        description: "Get workspace analytics summary including post performance, engagement metrics, and activity counts.",
        parameters: {
          type: "object",
          properties: {
            start_date: { type: "string", format: "date", description: "Start of analytics period (default: 30 days ago)" },
            end_date: { type: "string", format: "date", description: "End of analytics period (default: today)" }
          }
        }
      }
    end

    def get_icps_definition
      {
        name: "get_icps",
        description: "List Ideal Customer Profiles (ICPs) configured for the workspace.",
        parameters: {
          type: "object",
          properties: {
            search: { type: "string", description: "Search ICPs by name" },
            limit: { type: "integer", description: "Max results (default: 50)" }
          }
        }
      }
    end

    def create_icp_definition
      {
        name: "create_icp",
        description: "Create a new Ideal Customer Profile (ICP).",
        parameters: {
          type: "object",
          properties: {
            name: { type: "string", description: "ICP name (required)" },
            description: { type: "string", description: "Detailed description of this ICP" },
            job_titles: { type: "string", description: "Target job titles" },
            company_size: { type: "string", description: "Target company size range" },
            seniority_level: { type: "string", description: "Target seniority level" },
            department: { type: "string", description: "Target department" },
            pain_points: { type: "string", description: "Key pain points of this ICP" },
            goals: { type: "string", description: "Goals of this ICP" }
          },
          required: ["name"]
        }
      }
    end

    def get_industries_definition
      {
        name: "get_industries",
        description: "List industries configured for the workspace.",
        parameters: {
          type: "object",
          properties: {
            search: { type: "string", description: "Search industries by name" },
            limit: { type: "integer", description: "Max results (default: 50)" }
          }
        }
      }
    end

    def get_products_definition
      {
        name: "get_products",
        description: "List products configured for the workspace.",
        parameters: {
          type: "object",
          properties: {
            search: { type: "string", description: "Search products by name" },
            limit: { type: "integer", description: "Max results (default: 50)" }
          }
        }
      }
    end

    def get_team_members_definition
      {
        name: "get_team_members",
        description: "List workspace team members and their roles.",
        parameters: {
          type: "object",
          properties: {
            role: { type: "string", enum: %w[admin member], description: "Filter by workspace role" }
          }
        }
      }
    end

    def get_assets_definition
      {
        name: "get_assets",
        description: "List uploaded assets (images, documents, etc.) in the workspace.",
        parameters: {
          type: "object",
          properties: {
            type: { type: "string", description: "Filter by asset type (e.g. image, document, video)" },
            limit: { type: "integer", description: "Max results (default: 20)" }
          }
        }
      }
    end

    def generate_content_definition
      {
        name: "generate_content",
        description: "Generate AI-powered social media content for a given topic and platform.",
        parameters: {
          type: "object",
          properties: {
            topic: { type: "string", description: "Topic or subject for the post (required)" },
            platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Target platform (default: linkedin)" },
            tone: { type: "string", enum: %w[professional casual friendly authoritative humorous],
                    description: "Writing tone (default: professional)" },
            length: { type: "string", enum: %w[short medium long], description: "Post length (default: medium)" }
          },
          required: ["topic"]
        }
      }
    end

    def get_visitor_sessions_definition
      {
        name: "get_visitor_sessions",
        description: "Get recent website visitor sessions from the pixel tracking system (prospecting data).",
        parameters: {
          type: "object",
          properties: {
            since: { type: "string", format: "date", description: "Show sessions since this date (default: 7 days ago)" },
            limit: { type: "integer", description: "Max results (default: 20)" }
          }
        }
      }
    end

    def get_notifications_definition
      {
        name: "get_notifications",
        description: "Get recent notifications for the current user.",
        parameters: {
          type: "object",
          properties: {
            unread_only: { type: "boolean", description: "Only show unread notifications" },
            limit: { type: "integer", description: "Max results (default: 10)" }
          }
        }
      }
    end

    # ── Sprint 1: Write Gap Tool Definitions ──

    def publish_draft_definition
      {
        name: "publish_draft",
        description: "Publish a draft immediately to the connected social platform (e.g., LinkedIn). " \
                     "The draft must exist and the workspace must have the target platform connected. " \
                     "Use get_drafts first to find the draft ID, and get_integrations to verify a " \
                     "connected account exists.",
        parameters: {
          type: "object",
          properties: {
            draft_id: { type: "string", description: "The UUID of the draft to publish" },
            integration_id: {
              type: "string",
              description: "Specific integration UUID to publish through. If omitted, uses the workspace's default active integration for the draft's platform."
            },
            author_type: {
              type: "string",
              enum: %w[member organization],
              description: "Publish as personal profile (member) or company page (organization). Default: member."
            }
          },
          required: ["draft_id"]
        }
      }
    end

    def update_draft_definition
      {
        name: "update_draft",
        description: "Update an existing content draft. Can change content, platform, campaign association, or scheduled time.",
        parameters: {
          type: "object",
          properties: {
            draft_id: { type: "string", description: "The UUID of the draft to update" },
            content: { type: "string", description: "New content for the draft" },
            platform: {
              type: "string",
              enum: %w[linkedin twitter facebook instagram],
              description: "Change target platform"
            },
            campaign_id: { type: "string", description: "Associate with a campaign UUID" },
            scheduled_for: { type: "string", format: "date-time", description: "Schedule for publishing (ISO 8601)" }
          },
          required: ["draft_id"]
        }
      }
    end

    def delete_draft_definition
      {
        name: "delete_draft",
        description: "Delete a content draft permanently. Use get_drafts first to find the draft ID.",
        parameters: {
          type: "object",
          properties: {
            draft_id: { type: "string", description: "The UUID of the draft to delete" }
          },
          required: ["draft_id"]
        }
      }
    end

    def update_calendar_event_definition
      {
        name: "update_calendar_event",
        description: "Update a scheduled calendar event. Can reschedule, change content, platform, or campaign association.",
        parameters: {
          type: "object",
          properties: {
            event_id: { type: "string", description: "The calendar event UUID" },
            title: { type: "string", description: "New title" },
            content: { type: "string", description: "New post content" },
            platform: {
              type: "string",
              enum: %w[linkedin twitter facebook instagram],
              description: "Change target platform"
            },
            scheduled_for: { type: "string", format: "date-time", description: "New publish datetime (ISO 8601)" },
            campaign_id: { type: "string", description: "Associate with a campaign UUID" }
          },
          required: ["event_id"]
        }
      }
    end

    def delete_calendar_event_definition
      {
        name: "delete_calendar_event",
        description: "Cancel and delete a scheduled calendar event/post.",
        parameters: {
          type: "object",
          properties: {
            event_id: { type: "string", description: "The calendar event UUID to delete" }
          },
          required: ["event_id"]
        }
      }
    end

    def get_integrations_definition
      {
        name: "get_integrations",
        description: "List connected social platform integrations and their status. " \
                     "Shows which platforms (LinkedIn, Twitter, Slack) are connected, active, " \
                     "and available for publishing. Check this before attempting to publish a draft.",
        parameters: {
          type: "object",
          properties: {
            platform: {
              type: "string",
              enum: %w[linkedin twitter slack],
              description: "Filter by specific platform"
            }
          }
        }
      }
    end

    # ── Sprint 2: Feature Parity Tool Definitions ──

    def get_amplification_posts_definition
      {
        name: "get_amplification_posts",
        description: "List posts in the amplification queue. Amplification posts are content shared " \
                     "with team members for coordinated engagement (likes, comments, reshares).",
        parameters: {
          type: "object",
          properties: {
            status: {
              type: "string",
              enum: %w[active completed expired],
              description: "Filter by amplification status"
            },
            limit: { type: "integer", description: "Max results (default: 20)" }
          }
        }
      }
    end

    def create_amplification_post_definition
      {
        name: "create_amplification_post",
        description: "Add a post to the amplification queue for team members to engage with " \
                     "(like, comment, reshare). Requires the original post/calendar event ID.",
        parameters: {
          type: "object",
          properties: {
            calendar_event_id: { type: "string", description: "UUID of the published post/calendar event to amplify" },
            platform: {
              type: "string",
              enum: %w[linkedin twitter],
              description: "Platform the post is on (default: linkedin)"
            },
            content_preview: { type: "string", description: "Preview text for team members" },
            message: { type: "string", description: "Optional message to team about how to engage" },
            post_url: { type: "string", description: "Public URL of the live post" }
          },
          required: ["calendar_event_id"]
        }
      }
    end

    def join_amplification_post_definition
      {
        name: "join_amplification_post",
        description: "Join an amplification post as a participant, signaling that you will engage " \
                     "with the post (like, comment, or reshare it).",
        parameters: {
          type: "object",
          properties: {
            amplification_post_id: { type: "string", description: "UUID of the amplification post to join" }
          },
          required: ["amplification_post_id"]
        }
      }
    end

    def get_leaderboard_definition
      {
        name: "get_leaderboard",
        description: "Get the gamification leaderboard showing team member rankings by content " \
                     "performance (posts published, engagement earned, amplification participation).",
        parameters: {
          type: "object",
          properties: {
            period: {
              type: "string",
              enum: %w[week month quarter all_time],
              description: "Time period for rankings (default: month)"
            },
            team_id: { type: "string", description: "Filter to a specific team UUID" },
            limit: { type: "integer", description: "Max results (default: 10)" }
          }
        }
      }
    end

    def get_writing_samples_definition
      {
        name: "get_writing_samples",
        description: "List writing samples that define the workspace's brand voice and writing style. " \
                     "Use these samples to understand the desired tone before generating content.",
        parameters: {
          type: "object",
          properties: {
            limit: { type: "integer", description: "Max results (default: 20)" }
          }
        }
      }
    end

    def get_compose_prompts_definition
      {
        name: "get_compose_prompts",
        description: "List saved compose prompt templates for content generation. These are reusable " \
                     "prompts with pre-configured tone, structure, and platform settings.",
        parameters: {
          type: "object",
          properties: {
            limit: { type: "integer", description: "Max results (default: 20)" }
          }
        }
      }
    end

    def get_draft_definition
      {
        name: "get_draft",
        description: "Get full details of a single draft including complete content. " \
                     "Use this when you need to read, review, or reference a specific draft's full text. " \
                     "Use get_drafts (list) first to find the draft ID.",
        parameters: {
          type: "object",
          properties: {
            draft_id: { type: "string", description: "The UUID of the draft to retrieve" }
          },
          required: ["draft_id"]
        }
      }
    end

    def linkedin_direct_post_definition
      {
        name: "linkedin_direct_post",
        description: "Create and immediately publish a post to LinkedIn in one step. " \
                     "This is a convenience tool that creates a draft and publishes it. " \
                     "Requires an active LinkedIn integration. Use get_integrations to verify first.",
        parameters: {
          type: "object",
          properties: {
            content: { type: "string", description: "Post content to publish (required)" },
            author_type: {
              type: "string",
              enum: %w[member organization],
              description: "Publish as personal profile (member) or company page (organization). Default: member."
            },
            campaign_id: { type: "string", description: "Associate with a campaign UUID" },
            integration_id: { type: "string", description: "Specific LinkedIn integration UUID (optional)" }
          },
          required: ["content"]
        }
      }
    end

    # ── Sprint 5: Cross-System Tool Definitions ──

    def reply_to_linkedin_conversation_definition
      {
        name: "reply_to_linkedin_conversation",
        description: "Send a reply in a LinkedIn messaging conversation. Requires an active LinkedIn integration.",
        parameters: {
          type: "object",
          properties: {
            conversation_id: { type: "string", description: "LinkedIn conversation ID" },
            message: { type: "string", description: "Reply message text" }
          },
          required: %w[conversation_id message]
        }
      }
    end

    def get_onboarding_status_definition
      {
        name: "get_onboarding_status",
        description: "Check onboarding progress for the workspace. Shows which setup steps are " \
                     "completed and what remains (connect LinkedIn, add team members, etc.).",
        parameters: {
          type: "object",
          properties: {}
        }
      }
    end
  end
end
