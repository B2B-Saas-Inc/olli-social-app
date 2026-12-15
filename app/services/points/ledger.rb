# frozen_string_literal: true

module Points
  # The one place points are earned. Each credit has a key naming what earned
  # it, so the same thing never pays twice, however often it is reported. The
  # member's UserPointBalance#total_earned moves with every new entry, and the
  # leaderboard adds up the same entries, so the two always agree.
  class Ledger
    DRAFT = 1
    PUBLISHED = 3
    # What a like, comment or share is worth, whether a member receives it on
    # their own post or gives it to a colleague's through Olli.
    ENGAGEMENT = { "likes" => 1, "comments" => 2, "shares" => 3 }.freeze
    AMPLIFICATION = { "like" => 1, "comment" => 2, "repost" => 3 }.freeze
    # A share the network cannot confirm counts for less than one it can.
    SELF_REPORTED = 1
    # Reach on a member's personal LinkedIn posts: one point per this many
    # impressions, counted over all their posts so small ones still add up.
    IMPRESSIONS_PER_POINT = 100

    KINDS = %w[
      draft_created post_published
      engagement_likes engagement_comments engagement_shares linkedin_reach
      amplification_like amplification_comment amplification_repost amplification_self_reported
    ].freeze

    def self.credit(...)
      new.credit(...)
    end

    # backfill: credit what happened before the workspace's ledger began too.
    # Only the points:backfill task passes it.
    def initialize(backfill: false)
      @backfill = backfill
    end

    # Records the entry unless its key is already in the workspace's ledger.
    # Returns the entry, or nil when it was there before.
    def credit(workspace:, user:, kind:, points:, key:, source: nil, quantity: 1, occurred_at: Time.current)
      return if points.to_i <= 0 || user.nil?

      PointEntry.transaction do
        inserted = PointEntry.insert_all(
          [{ workspace_id: workspace.id, user_id: user.id, kind: kind, points: points, quantity: quantity, key: key,
             source_type: (source.class.base_class.name if source), source_id: source&.id, occurred_at: occurred_at,
             created_at: Time.current }],
          unique_by: %i[workspace_id key], returning: %w[id]
        )
        next if inserted.rows.empty?

        balance = UserPointBalance.create_or_find_by!(user_id: user.id, workspace_id: workspace.id)
        balance.with_lock { balance.add_points!(points) }
        PointEntry.find(inserted.rows.first.first)
      end
    end

    def draft_created(draft)
      return unless started?(draft.workspace, draft.created_at)

      credit(workspace: draft.workspace, user: draft.user, kind: "draft_created", points: DRAFT,
             key: "draft:#{draft.id}", source: draft, occurred_at: draft.created_at)
    end

    def post_published(event)
      at = event.published_at || event.updated_at
      return unless event.status_published? && event.user && !event.imported? && started?(event.workspace, at)

      credit(workspace: event.workspace, user: event.user, kind: "post_published", points: PUBLISHED,
             key: "published:#{event.id}", source: event, occurred_at: at)
    end

    # Credits what a LinkedIn post gained since it was last credited. Each step
    # is keyed by the count it reached, so a repeated read adds nothing and a
    # count that falls takes nothing back.
    def linkedin_engagement(event)
      return unless event.platform == "linkedin" && event.status_published? && event.user
      return unless started?(event.workspace, event.published_at || event.created_at)

      metrics = event.linkedin_metrics || {}
      ENGAGEMENT.each do |metric, value|
        count = metrics[metric].to_i
        credited = PointEntry.where(workspace_id: event.workspace_id, source_type: "CalendarEvent", source_id: event.id,
                                    kind: "engagement_#{metric}").sum(:quantity)
        gained = count - credited
        next unless gained.positive?

        credit(workspace: event.workspace, user: event.user, kind: "engagement_#{metric}", points: gained * value,
               quantity: gained, key: "engagement:#{event.id}:#{metric}:#{count}", source: event)
      end
    end

    # Credits a member's LinkedIn reach: impressions LinkedIn gave the author
    # on their personal posts (company-page estimates never count). Each credit
    # is keyed by the member's running point count, so reading the same numbers
    # again adds nothing and a count that falls takes nothing back.
    def linkedin_reach(workspace, user)
      return if user.nil?

      impressions = measured_posts(workspace, user).sum(Arel.sql("(calendar_events.linkedin_metrics->>'impressions')::bigint")).to_i
      credited = PointEntry.where(workspace_id: workspace.id, user_id: user.id, kind: "linkedin_reach")
                           .pick(Arel.sql("COALESCE(SUM(quantity), 0)"), Arel.sql("COALESCE(SUM(points), 0)"))
      reached = impressions / IMPRESSIONS_PER_POINT
      return unless reached > credited[1].to_i

      credit(workspace: workspace, user: user, kind: "linkedin_reach", points: reached - credited[1].to_i,
             quantity: impressions - credited[0].to_i, key: "linkedin_reach:#{user.id}:#{reached}")
    end

    def amplification(action)
      return unless action.verified? || action.self_reported?

      if action.verified?
        credit(workspace: action.workspace, user: action.user, kind: "amplification_#{action.kind}",
               points: AMPLIFICATION.fetch(action.kind), key: "amplification_action:#{action.id}",
               source: action, occurred_at: action.verified_at || Time.current)
      else
        # One self-report per post, however many networks or rejoins.
        credit(workspace: action.workspace, user: action.user, kind: "amplification_self_reported",
               points: SELF_REPORTED, key: "amplification_self_report:#{action.amplification_post_id}:#{action.user_id}",
               source: action, occurred_at: action.created_at)
      end
    end

    private

    def measured_posts(workspace, user)
      scope = workspace.calendar_events.where(user: user, platform: "linkedin", status: :published)
                       .where("calendar_events.author_type IS DISTINCT FROM 'organization'")
                       .where("calendar_events.linkedin_metrics->>'impressions_source' = 'member_analytics'")
      return scope if @backfill

      scope.where("COALESCE(calendar_events.published_at, calendar_events.created_at) >= ?", workspace.points_started_at)
    end

    # Nothing from before the workspace's ledger began is credited here; that
    # is a backfill, which someone has to ask for (points:backfill).
    def started?(workspace, at)
      at.present? && (@backfill || at >= workspace.points_started_at)
    end
  end
end
