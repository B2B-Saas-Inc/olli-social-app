# frozen_string_literal: true

module Points
  # Credits whatever the ledger is missing for one workspace: drafts, published
  # posts, LinkedIn engagement and reach, and settled amplification actions. Posts reach
  # "published" by several paths that skip callbacks, so this sweep is what
  # makes sure each is counted. The ledger's keys make running it again harmless.
  class Reconcile
    # Engagement is read again for posts this recent (LinkedinSyncJob reads 90 days).
    ENGAGEMENT_WINDOW = 90.days

    Result = Data.define(:entries, :points)

    def initialize(workspace, backfill: false)
      @workspace = workspace
      @backfill = backfill
      @ledger = Ledger.new(backfill: backfill)
    end

    # dry_run: work out what would be credited, then roll it back.
    def call(dry_run: false)
      result = nil
      PointEntry.transaction do
        before = totals
        drafts.find_each { |draft| @ledger.draft_created(draft) }
        published.find_each { |event| @ledger.post_published(event) }
        linkedin.find_each { |event| @ledger.linkedin_engagement(event) }
        reach_members.each { |user| @ledger.linkedin_reach(@workspace, user) }
        actions.find_each { |action| @ledger.amplification(action) }
        after = totals
        result = Result.new(entries: after[0] - before[0], points: after[1] - before[1])
        raise ActiveRecord::Rollback if dry_run
      end
      result
    end

    private

    def since
      @backfill ? nil : @workspace.points_started_at
    end

    def totals
      PointEntry.where(workspace_id: @workspace.id).pick(Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(points), 0)"))
    end

    def drafts
      scope = @workspace.drafts.includes(:workspace, :user)
      scope = scope.where(created_at: since..) if since
      uncredited(scope, "draft:")
    end

    # Posts imported from a network were not made in Olli, so they earn nothing.
    def published
      scope = @workspace.calendar_events.status_published.made_in_olli.where.not(user_id: nil).includes(:workspace, :user)
      scope = scope.where("COALESCE(calendar_events.published_at, calendar_events.updated_at) >= ?", since) if since
      uncredited(scope, "published:")
    end

    def linkedin
      scope = @workspace.calendar_events.status_published.where(platform: "linkedin").where.not(user_id: nil)
                        .where.not(linkedin_metrics: [nil, {}]).includes(:workspace, :user)
      scope = scope.where("COALESCE(calendar_events.published_at, calendar_events.created_at) >= ?", [since, ENGAGEMENT_WINDOW.ago].max) if since
      scope
    end

    # Members with impressions LinkedIn gave them as authors.
    def reach_members
      authors = @workspace.calendar_events.where(platform: "linkedin", status: :published)
                          .where("calendar_events.linkedin_metrics->>'impressions_source' = 'member_analytics'")
      User.where(id: authors.select(:user_id))
    end

    def actions
      scope = AmplificationAction.where(workspace_id: @workspace.id).credited.includes(:workspace, :user)
      scope = scope.where(created_at: since..) if since
      scope
    end

    # Rows with no ledger entry keyed "<prefix><id>" yet.
    def uncredited(scope, prefix)
      rows = scope.klass.arel_table
      entries = PointEntry.arel_table
      id_text = Arel::Nodes::NamedFunction.new("CAST", [rows[:id].as("text")])
      key = Arel::Nodes::NamedFunction.new("CONCAT", [Arel::Nodes.build_quoted(prefix), id_text])
      credited = entries.project(Arel.sql("1"))
                        .where(entries[:workspace_id].eq(rows[:workspace_id]).and(entries[:key].eq(key)))
      scope.where(credited.exists.not)
    end
  end
end
