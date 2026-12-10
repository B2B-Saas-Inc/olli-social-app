# frozen_string_literal: true

class LinkedinSyncJob < ApplicationJob
  queue_as :default

  # Import LinkedIn posts (including natively posted ones) and sync their metrics
  def perform(workspace_id)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    integration = workspace.integrations.primary_linkedin
    return unless integration

    # Step 1: Import posts from LinkedIn (includes natively posted content)
    Linkedin::SyncService.new(integration).sync!
    # LinkedIn turned the connection away: nothing below can succeed.
    return if integration.status_error?

    # Step 2: Fetch per-post social metrics (likes/comments/shares)
    post_service = Linkedin::PostService.new(integration)

    posts_to_sync = workspace.calendar_events
                             .where(platform: "linkedin", status: :published)
                             .where.not(linkedin_post_id: [nil, ""])
                             .where(
                               "linkedin_metrics = '{}' OR linkedin_metrics IS NULL " \
                               "OR linkedin_metrics->>'synced_at' IS NULL " \
                               "OR linkedin_metrics->>'synced_at' < ?",
                               1.hour.ago.iso8601
                             )
                             .order(scheduled_for: :desc)

    Rails.logger.info("[LinkedinSyncJob] Syncing metrics for #{posts_to_sync.count} posts in workspace #{workspace_id}")

    synced = 0
    failed = 0
    failures = []

    posts_to_sync.find_each do |event|
      result = sync_post_metrics(event, post_service, failures)
      if result
        synced += 1
      else
        failed += 1
      end

      # Rate limit: LinkedIn allows ~100 calls/day for socialActions.
      sleep(0.5)
    rescue Faraday::TooManyRequestsError => e
      Rails.logger.warn("[LinkedinSyncJob] Rate limited after #{synced} posts, stopping. #{e.message}")
      break
    end

    Rails.logger.info("[LinkedinSyncJob] Per-post sync completed: #{synced} synced, #{failed} failed")
    report_post_failures(integration, failures)

    # Step 3: For organization posts, fetch aggregate impressions from
    # organizationalEntityShareStatistics and distribute proportionally.
    #
    # LinkedIn's REST API does not support per-share impression filtering
    # (returns 400), so we fetch the aggregate org impression count and
    # distribute it across posts proportionally based on engagement
    # (likes + comments + shares). This gives a reasonable per-post estimate
    # while ensuring the dashboard totals are accurate.
    distribute_org_impressions(workspace, integration, post_service)
    Amplification::Metrics.new(workspace).call

    integration.update(last_sync_at: Time.current)
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to sync workspace #{workspace_id}: #{e.message}")
    raise if retries_remaining?

    Rails.error.report(e, handled: true)
  end

  private

  # Adds [sync_stage, post URN, error] to failures for anything that went wrong.
  def sync_post_metrics(event, post_service, failures)
    # Pass the event's author_type so PostService uses the correct LinkedIn API
    response = post_service.fetch_post_metrics(
      event.linkedin_post_id,
      author_type: event.author_type
    )

    unless response[:success]
      # A post that is gone from LinkedIn comes back without an exception.
      failures << ["post_metrics", event.linkedin_post_id, response[:exception]] if response[:exception]
      return false
    end

    impressions_error = response[:impressions_error]
    failures << ["post_impressions", event.linkedin_post_id, impressions_error] if impressions_error

    metrics_data = response[:data]
    existing = event.linkedin_metrics || {}

    # For org posts, preserve existing impressions/clicks if already distributed —
    # they will be overwritten by distribute_org_impressions later.
    event.update!(
      linkedin_metrics: existing.merge(
        "likes" => metrics_data[:likes].to_i,
        "comments" => metrics_data[:comments].to_i,
        "shares" => metrics_data[:shares].to_i,
        "synced_at" => Time.current.iso8601
      ).merge(
        # Only overwrite impressions/clicks from per-post fetch if they are non-zero
        # (personal posts) — org posts will get their values from aggregate distribution.
        if metrics_data[:impressions].to_i > 0 || event.author_type != "organization"
          {
            "impressions" => metrics_data[:impressions].to_i,
            "clicks" => metrics_data[:clicks].to_i
          }
        else
          {}
        end
      )
    )
    Points::Ledger.new.linkedin_engagement(event)
    true
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to sync metrics for event #{event.id}: #{e.message}")
    failures << ["post_metrics", event.linkedin_post_id, e]
    false
  end

  # One report per stage and error class: a single cause can fail every post in
  # a run. Each post is still logged where it fails.
  def report_post_failures(integration, failures)
    failures.group_by { |stage, _, error| [stage, error.class] }.each do |(stage, _), group|
      Rails.error.report(group.first.last, handled: true, context: {
                           user_id: integration.user_id,
                           feature: "linkedin_sync",
                           workspace_id: integration.workspace_id,
                           integration_id: integration.id,
                           sync_stage: stage,
                           failed_posts: group.size,
                           post_ids: group.first(5).map { |_, post_id, _| post_id }
                         })
    end
  end

  # Fetch aggregate organization stats and distribute impressions/clicks
  # across org posts proportionally based on engagement.
  def distribute_org_impressions(workspace, integration, post_service)
    org_id = integration.platform_settings&.dig("selected_organization_id")
    unless org_id
      Rails.logger.warn("[LinkedinSyncJob] No selected_organization_id for integration #{integration.id}, skipping org impression distribution")
      return
    end

    # Fetch aggregate stats from LinkedIn
    aggregate = post_service.fetch_analytics(organization_id: org_id)
    if aggregate.empty?
      Rails.logger.warn("[LinkedinSyncJob] Empty aggregate stats for org #{org_id}")
      return
    end

    total_org_impressions = aggregate[:total_impressions].to_i
    total_org_clicks = aggregate[:total_clicks].to_i

    Rails.logger.info("[LinkedinSyncJob] Org #{org_id} aggregate: impressions=#{total_org_impressions} clicks=#{total_org_clicks}")
    return if total_org_impressions == 0

    # Get all org posts for this workspace
    org_posts = workspace.calendar_events
                         .where(platform: "linkedin", status: :published, author_type: "organization")
                         .where.not(linkedin_post_id: [nil, ""])

    return if org_posts.empty?

    # Calculate engagement weight for each post
    # (likes + comments + shares) as a share of total engagement
    post_weights = {}
    total_engagement = 0

    org_posts.each do |post|
      metrics = post.linkedin_metrics || {}
      engagement = metrics["likes"].to_i + metrics["comments"].to_i + metrics["shares"].to_i
      post_weights[post.id] = engagement
      total_engagement += engagement
    end

    # Distribute impressions proportionally.
    # If no post has any engagement, distribute evenly.
    org_posts.each do |post|
      weight = if total_engagement > 0
                 post_weights[post.id].to_f / total_engagement
               else
                 1.0 / org_posts.count
               end

      estimated_impressions = (total_org_impressions * weight).round
      estimated_clicks = (total_org_clicks * weight).round

      existing = post.linkedin_metrics || {}
      post.update!(
        linkedin_metrics: existing.merge(
          "impressions" => estimated_impressions,
          "clicks" => estimated_clicks,
          "impressions_source" => "aggregate_distribution",
          "synced_at" => Time.current.iso8601
        )
      )
    end

    # Also store the raw aggregate on the integration for the analytics controller
    integration.update(
      platform_settings: integration.platform_settings.merge(
        "org_aggregate_impressions" => total_org_impressions,
        "org_aggregate_clicks" => total_org_clicks,
        "org_aggregate_synced_at" => Time.current.iso8601
      )
    )

    Rails.logger.info("[LinkedinSyncJob] Distributed #{total_org_impressions} impressions across #{org_posts.count} org posts")
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to distribute org impressions: #{e.message}")
    Rails.error.report(e, handled: true)
  end

  def retries_remaining?
    executions < 3
  end
end
