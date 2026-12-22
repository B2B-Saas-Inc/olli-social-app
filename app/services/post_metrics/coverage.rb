# frozen_string_literal: true

module PostMetrics
  # What Olli can read for each network a workspace has connected, so that the
  # analytics page can say why a number is missing instead of showing zero.
  module Coverage
    NETWORKS = %w[linkedin twitter facebook instagram threads bluesky youtube reddit].freeze

    # Metrics a network never reports, whatever the permissions.
    NEVER = {
      "linkedin" => %w[views], "twitter" => %w[views], "bluesky" => %w[impressions views],
      "youtube" => %w[impressions shares], "facebook" => %w[impressions], "instagram" => %w[impressions],
      "threads" => %w[impressions], "reddit" => %w[impressions]
    }.freeze

    # @return [Array<Hash>] one entry per connected network, and Reddit once a
    #   post was added: it has no connection
    def self.for(workspace)
      connected = workspace.integrations.status_active.where(platform: NETWORKS).group_by(&:platform)
      connected["reddit"] = [] if workspace.calendar_events.exists?(platform: "reddit")
      NETWORKS.filter_map { |platform| entry(workspace, platform, connected[platform]) if connected[platform] }
    end

    def self.entry(workspace, platform, integrations)
      base = { platform: platform, sync: "automatic", status: "ok", missing_permission: nil, message: nil,
               next_sync_at: nil, unavailable: NEVER.fetch(platform, []) }
      with_problem(base.merge(details(workspace, platform, integrations)), integrations)
    end

    # What went wrong with the latest read, ahead of the permission note.
    def self.with_problem(entry, integrations)
      problem = integrations.filter_map { |integration| integration.platform_settings.to_h[Sync::PROBLEM] }
                            .max_by { |found| found["at"].to_s }
      return entry if problem.nil? || entry[:status] == "not_on_plan"

      text = problem["failed"] ? "The last read failed. #{problem["message"]}" : problem["message"]
      entry.merge(status: problem["failed"] ? "failed" : entry[:status], message: [text, entry[:message]].compact.join(" "))
    end

    def self.details(workspace, platform, integrations)
      case platform
      when "twitter" then twitter(workspace)
      when "reddit"
        { sync: "manual", message: "Reddit numbers come from the Olli Chrome extension. To update a post, open it on Reddit and add it again." }
      when "facebook"
        unless every?(integrations, Fetchers::Facebook::INSIGHTS_SCOPE)
          return waiting(Fetchers::Facebook::INSIGHTS_SCOPE, %w[impressions views],
                         "Views need the read_insights permission. Likes, comments and shares are read now.", status: "partial")
        end

        {}
      when "instagram"
        unless every?(integrations, Fetchers::Instagram::INSIGHTS_SCOPE)
          return waiting(Fetchers::Instagram::INSIGHTS_SCOPE, %w[impressions views shares],
                         "Views and shares need the instagram_manage_insights permission. Likes and comments are read now.",
                         status: "partial")
        end

        {}
      when "threads"
        unless every?(integrations, Fetchers::Threads::SCOPE)
          return waiting(Fetchers::Threads::SCOPE, %w[impressions views likes comments shares],
                         "Threads numbers need the threads_manage_insights permission. Reconnect the profile once it is granted.",
                         status: "needs_permission")
        end

        {}
      else {}
      end
    end

    def self.twitter(workspace)
      unless Social::XAccess.allowed?(workspace)
        # Numbers read before the plan changed still show; they just stop updating.
        return { sync: "manual", status: "not_on_plan", message: Social::XAccess::MESSAGE }
      end

      { sync: "manual", next_sync_at: ManualXSync.next_sync_at(workspace),
        message: "X charges for every read, so X numbers update only when you sync them, once a day." }
    end

    def self.every?(integrations, scope)
      integrations.all? { |integration| integration.scopes.to_a.include?(scope) }
    end

    def self.waiting(scope, unavailable, message, status:)
      { status: status, missing_permission: scope, unavailable: unavailable, message: message }
    end
    private_class_method :entry, :with_problem, :details, :twitter, :every?, :waiting
  end
end
