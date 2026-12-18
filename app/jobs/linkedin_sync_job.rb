# frozen_string_literal: true

class LinkedinSyncJob < ApplicationJob
  queue_as :default

  # How far back LinkedIn keeps share statistics.
  STATISTICS_WINDOW = 12.months

  # Import LinkedIn posts (including natively posted ones) and sync their metrics
  def perform(workspace_id)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    integration = workspace.integrations.primary_linkedin
    return unless integration

    # Each employee's personal post analytics, read through their own
    # connection. Queued once, not again on a retry of this job.
    LinkedinMemberAnalyticsJob.perform_later(workspace.id) if executions <= 1

    # Step 1: Import posts from LinkedIn (includes natively posted content)
    Linkedin::SyncService.new(integration).sync!
    # LinkedIn turned the connection away: nothing below can succeed.
    return if integration.status_error?

    # Step 2: Fetch per-post social metrics (likes/comments/shares). Personal
    # post impressions come from LinkedinMemberAnalyticsJob: LinkedIn gives them
    # to the post's author only, not to this connection.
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

    # Step 3: Impressions and clicks of the page's own posts.
    sync_org_post_statistics(workspace, integration, post_service)
    Amplification::Metrics.new(workspace).call

    integration.update(last_sync_at: Time.current)
    Agents::Events.emit("metrics_synced", workspace_id: workspace.id) if synced.positive?
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to sync workspace #{workspace_id}: #{e.message}")
    raise if retries_remaining?

    Rails.error.report(e, handled: true)
  end

  private

  # Adds [sync_stage, post URN, error] to failures for anything that went wrong.
  def sync_post_metrics(event, post_service, failures)
    response = post_service.fetch_post_metrics(event.linkedin_post_id)

    unless response[:success]
      # A post that is gone from LinkedIn comes back without an exception.
      failures << ["post_metrics", event.linkedin_post_id, response[:exception]] if response[:exception]
      return false
    end

    metrics_data = response[:data]
    # Read just before writing: LinkedinMemberAnalyticsJob writes impressions
    # to the same column, and they must not be lost.
    existing = event.reload.linkedin_metrics || {}

    # Impressions and clicks are left as they are: the member analytics sync
    # (personal posts) or distribute_org_impressions (company page posts) owns them.
    event.update!(
      linkedin_metrics: existing.merge(
        "likes" => metrics_data[:likes].to_i,
        "comments" => metrics_data[:comments].to_i,
        "shares" => metrics_data[:shares].to_i,
        "synced_at" => Time.current.iso8601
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

  # Writes each company page post's own lifetime impressions and clicks, and
  # keeps the page's aggregate on the integration for the analytics totals.
  #
  # LinkedIn keeps share statistics for 12 months. Older posts keep what they
  # had, except figures from the old even split, which were never measured.
  def sync_org_post_statistics(workspace, integration, post_service)
    org_id = integration.platform_settings&.dig("selected_organization_id")
    unless org_id
      Rails.logger.warn("[LinkedinSyncJob] No selected_organization_id for integration #{integration.id}, skipping page post statistics")
      return
    end

    org_posts = workspace.calendar_events
                         .where(platform: "linkedin", status: :published, author_type: "organization")
                         .where.not(linkedin_post_id: [nil, ""])
    recent = org_posts.where(scheduled_for: STATISTICS_WINDOW.ago..)

    stats = post_service.fetch_org_post_statistics(org_id, recent.pluck(:linkedin_post_id))
    recent.find_each do |post|
      measured = stats[post.linkedin_post_id] or next

      post.update!(linkedin_metrics: (post.linkedin_metrics || {}).merge(
        "impressions" => measured[:impressions],
        "clicks" => measured[:clicks],
        "impressions_source" => "post_statistics",
        "synced_at" => Time.current.iso8601
      ))
    end

    org_posts.where.not(id: recent.select(:id))
             .where("linkedin_metrics->>'impressions_source' = 'aggregate_distribution'")
             .find_each do |post|
      post.update!(linkedin_metrics: post.linkedin_metrics.except("impressions", "clicks", "impressions_source"))
    end

    store_org_aggregate(integration, post_service, org_id)
  rescue StandardError => e
    Rails.logger.error("[LinkedinSyncJob] Failed to sync page post statistics: #{e.message}")
    Rails.error.report(e, handled: true, context: {
                         user_id: integration.user_id,
                         feature: "linkedin_sync",
                         workspace_id: integration.workspace_id,
                         integration_id: integration.id,
                         sync_stage: "org_post_statistics"
                       })
  end

  # The page's lifetime totals, which the analytics totals fall back on.
  def store_org_aggregate(integration, post_service, org_id)
    aggregate = post_service.fetch_analytics(organization_id: org_id)
    return if aggregate.empty?

    integration.update(
      platform_settings: integration.platform_settings.merge(
        "org_aggregate_impressions" => aggregate[:total_impressions].to_i,
        "org_aggregate_clicks" => aggregate[:total_clicks].to_i,
        "org_aggregate_synced_at" => Time.current.iso8601
      )
    )
  end

  def retries_remaining?
    executions < 3
  end
end
